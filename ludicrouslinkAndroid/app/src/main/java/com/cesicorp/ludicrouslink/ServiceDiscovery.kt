package com.cesicorp.ludicrouslink

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.util.Log
import androidx.core.content.ContextCompat

class ServiceDiscovery(private val context: Context) {

    private val nsdManager = context.getSystemService(Context.NSD_SERVICE) as NsdManager
    private var discoveryListener: NsdManager.DiscoveryListener? = null
    private var multicastLock: WifiManager.MulticastLock? = null
    private var modernResolver: ModernResolver? = null

    private val discoveredGateways = mutableListOf<GatewayInfo>()
    private var onGatewayFound: ((GatewayInfo) -> Unit)? = null

    data class GatewayInfo(
        val name: String,
        val host: String,
        val port: Int
    )

    fun startDiscovery(onFound: (GatewayInfo) -> Unit) {
        onGatewayFound = onFound
        acquireMulticast()

        discoveryListener = object : NsdManager.DiscoveryListener {
            override fun onDiscoveryStarted(serviceType: String) {
                Log.i(TAG, "Service discovery started: $serviceType")
            }

            override fun onServiceFound(serviceInfo: NsdServiceInfo) {
                Log.i(TAG, "Service found: ${serviceInfo.serviceName} type=${serviceInfo.serviceType}")
                if (!isOurService(serviceInfo.serviceType)) return
                resolveService(serviceInfo)
            }

            override fun onServiceLost(serviceInfo: NsdServiceInfo) {
                Log.i(TAG, "Service lost: ${serviceInfo.serviceName}")
                discoveredGateways.removeIf { it.name == serviceInfo.serviceName }
            }

            override fun onDiscoveryStopped(serviceType: String) {
                Log.i(TAG, "Discovery stopped: $serviceType")
            }

            override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) {
                Log.e(TAG, "Discovery start failed: Error code $errorCode")
                stopDiscovery()
            }

            override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) {
                Log.e(TAG, "Discovery stop failed: Error code $errorCode")
            }
        }

        try {
            nsdManager.discoverServices(SERVICE_TYPE, NsdManager.PROTOCOL_DNS_SD, discoveryListener)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to start discovery", e)
        }
    }

    private fun resolveService(serviceInfo: NsdServiceInfo) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            if (modernResolver == null) {
                modernResolver = ModernResolver(nsdManager, context, ::publish)
            }
            modernResolver?.resolve(serviceInfo)
        } else {
            resolveLegacy(serviceInfo)
        }
    }

    @androidx.annotation.RequiresApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
    private class ModernResolver(
        private val nsdManager: NsdManager,
        private val context: Context,
        private val publish: (NsdServiceInfo) -> Unit
    ) {
        private val callbacks = mutableListOf<Pair<NsdServiceInfo, NsdManager.ServiceInfoCallback>>()

        fun resolve(serviceInfo: NsdServiceInfo) {
            val callback = object : NsdManager.ServiceInfoCallback {
                override fun onServiceInfoCallbackRegistrationFailed(errorCode: Int) {
                    Log.e(TAG, "Service info callback failed: $errorCode")
                }

                override fun onServiceUpdated(updated: NsdServiceInfo) {
                    publish(updated)
                }

                override fun onServiceLost() {
                    Log.i(TAG, "Resolved service lost: ${serviceInfo.serviceName}")
                }

                override fun onServiceInfoCallbackUnregistered() {}
            }
            try {
                nsdManager.registerServiceInfoCallback(
                    serviceInfo,
                    ContextCompat.getMainExecutor(context),
                    callback
                )
                callbacks.add(serviceInfo to callback)
            } catch (e: Exception) {
                Log.e(TAG, "Failed to register service info callback", e)
            }
        }

        fun stop() {
            for ((info, callback) in callbacks) {
                try {
                    nsdManager.unregisterServiceInfoCallback(info, callback)
                } catch (e: Exception) {
                    Log.w(TAG, "Failed to unregister service callback", e)
                }
            }
            callbacks.clear()
        }
    }

    @Suppress("DEPRECATION")
    private fun resolveLegacy(serviceInfo: NsdServiceInfo) {
        val listener = object : NsdManager.ResolveListener {
            override fun onResolveFailed(serviceInfo: NsdServiceInfo, errorCode: Int) {
                Log.e(TAG, "Resolve failed: $errorCode")
            }

            override fun onServiceResolved(resolved: NsdServiceInfo) {
                publish(resolved)
            }
        }
        try {
            nsdManager.resolveService(serviceInfo, listener)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to resolve service", e)
        }
    }

    private fun publish(serviceInfo: NsdServiceInfo) {
        val hostAddress = hostOf(serviceInfo)
        if (hostAddress.isEmpty()) {
            Log.w(TAG, "Resolved ${serviceInfo.serviceName} with no host")
            return
        }
        val gateway = GatewayInfo(
            name = serviceInfo.serviceName,
            host = hostAddress,
            port = serviceInfo.port
        )
        if (discoveredGateways.any { it.host == gateway.host && it.port == gateway.port }) return
        discoveredGateways.add(gateway)
        onGatewayFound?.invoke(gateway)
        Log.i(TAG, "Gateway discovered: ${gateway.host}:${gateway.port}")
    }

    private fun hostOf(serviceInfo: NsdServiceInfo): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            val addresses = serviceInfo.hostAddresses
            val ipv4 = addresses.firstOrNull { it.address.size == 4 }?.hostAddress
            if (!ipv4.isNullOrEmpty()) return ipv4
            return addresses.firstOrNull()?.hostAddress ?: ""
        }
        @Suppress("DEPRECATION")
        return serviceInfo.host?.hostAddress ?: ""
    }

    fun stopDiscovery() {
        try {
            discoveryListener?.let { nsdManager.stopServiceDiscovery(it) }
        } catch (e: Exception) {
            Log.e(TAG, "Failed to stop discovery", e)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            modernResolver?.stop()
        }
        modernResolver = null
        discoveredGateways.clear()
        releaseMulticast()
        Log.i(TAG, "Discovery stopped")
    }

    fun getDiscoveredGateways(): List<GatewayInfo> = discoveredGateways.toList()

    private fun acquireMulticast() {
        try {
            val wifi = context.applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
            multicastLock = wifi.createMulticastLock("ludicrouslink-mdns").apply {
                setReferenceCounted(false)
                acquire()
            }
        } catch (e: Exception) {
            Log.w(TAG, "Multicast lock not acquired", e)
        }
    }

    private fun releaseMulticast() {
        try {
            multicastLock?.takeIf { it.isHeld }?.release()
        } catch (e: Exception) {
            Log.w(TAG, "Multicast lock release failed", e)
        }
        multicastLock = null
    }

    private fun isOurService(type: String): Boolean {
        return type.lowercase().contains("_ludicrouslink._tcp")
    }

    companion object {
        private const val TAG = "ServiceDiscovery"
        private const val SERVICE_TYPE = "_ludicrouslink._tcp."
    }
}
