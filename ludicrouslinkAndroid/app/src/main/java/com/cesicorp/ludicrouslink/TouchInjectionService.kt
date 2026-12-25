package com.cesicorp.ludicrouslink

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.content.ComponentName
import android.content.Context
import android.graphics.Path
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.Log
import android.view.accessibility.AccessibilityEvent
import ludicrouslink.TouchAction
import ludicrouslink.TouchEvent
import java.util.ArrayDeque

class TouchInjectionService : AccessibilityService() {

    private data class Pending(val action: Byte, val x: Float, val y: Float)

    private val handler = Handler(Looper.getMainLooper())
    private val pending = ArrayDeque<Pending>()
    private var stroke: GestureDescription.StrokeDescription? = null
    private var lastX = 0f
    private var lastY = 0f
    private var dispatching = false

    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
        Log.i(TAG, "Touch injection service connected")
    }

    override fun onUnbind(intent: android.content.Intent?): Boolean {
        instance = null
        handler.post {
            pending.clear()
            stroke = null
            dispatching = false
        }
        Log.i(TAG, "Touch injection service disconnected")
        return super.onUnbind(intent)
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {}

    override fun onInterrupt() {}

    private fun enqueue(action: Byte, x: Float, y: Float) {
        handler.post {
            if (action == TouchAction.Move) {
                val last = pending.peekLast()
                if (last != null && last.action == TouchAction.Move) {
                    pending.pollLast()
                }
            }
            pending.addLast(Pending(action, x, y))
            pump()
        }
    }

    private fun pump() {
        if (dispatching) return
        val next = pending.pollFirst() ?: return
        val gesture = buildGesture(next) ?: run {
            pump()
            return
        }
        dispatching = true
        val accepted = dispatchGesture(gesture, object : GestureResultCallback() {
            override fun onCompleted(gestureDescription: GestureDescription?) {
                dispatching = false
                pump()
            }

            override fun onCancelled(gestureDescription: GestureDescription?) {
                Log.w(TAG, "Gesture cancelled at action=${next.action}")
                stroke = null
                dispatching = false
                pump()
            }
        }, null)
        if (!accepted) {
            Log.w(TAG, "dispatchGesture rejected action=${next.action}")
            stroke = null
            dispatching = false
        }
    }

    private fun buildGesture(event: Pending): GestureDescription? {
        val dm = resources.displayMetrics
        val x = (event.x * dm.widthPixels).coerceIn(0f, (dm.widthPixels - 1).toFloat())
        val y = (event.y * dm.heightPixels).coerceIn(0f, (dm.heightPixels - 1).toFloat())

        val action = when (event.action) {
            TouchAction.Move -> if (stroke == null) TouchAction.Down else TouchAction.Move
            TouchAction.Up, TouchAction.Cancel -> if (stroke == null) return null else event.action
            else -> event.action
        }

        val path = Path()
        val strokeDesc = when (action) {
            TouchAction.Down -> {
                path.moveTo(x, y)
                GestureDescription.StrokeDescription(path, 0, STROKE_MS, true)
            }
            TouchAction.Move -> {
                path.moveTo(lastX, lastY)
                path.lineTo(nudge(lastX, x), nudge(lastY, y))
                stroke?.continueStroke(path, 0, STROKE_MS, true)
            }
            TouchAction.Up, TouchAction.Cancel -> {
                path.moveTo(lastX, lastY)
                path.lineTo(nudge(lastX, x), nudge(lastY, y))
                stroke?.continueStroke(path, 0, STROKE_MS, false)
            }
            else -> null
        } ?: return null

        stroke = if (action == TouchAction.Up || action == TouchAction.Cancel) null else strokeDesc
        lastX = x
        lastY = y

        return GestureDescription.Builder().addStroke(strokeDesc).build()
    }

    private fun nudge(from: Float, to: Float): Float {
        return if (from == to) to + 0.5f else to
    }

    companion object {
        private const val TAG = "TouchInjectionService"
        private const val STROKE_MS = 16L

        var instance: TouchInjectionService? = null
            private set

        fun inject(event: TouchEvent) {
            val service = instance
            if (service == null) {
                Log.w(TAG, "Service not running")
                return
            }
            service.enqueue(event.action, event.x, event.y)
        }

        fun isEnabled(context: Context): Boolean {
            val expected = ComponentName(context, TouchInjectionService::class.java).flattenToString()
            val enabled = Settings.Secure.getString(
                context.contentResolver,
                Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES
            ) ?: return false
            return enabled.split(':').any { it.equals(expected, ignoreCase = true) }
        }
    }
}
