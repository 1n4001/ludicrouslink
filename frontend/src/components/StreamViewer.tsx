import React, { useEffect, useRef, useState, useCallback } from 'react';
import { H264VideoDecoder } from '../services/H264Decoder';
import { TinyH264Decoder } from '../services/TinyH264Decoder';
import { Controls } from './Controls';
import * as flatbuffers from 'flatbuffers';
import { ServerMessage, ServerPayload, CodecInfo, VideoFrame, ClientMessage, ClientPayload, TouchEvent, TouchAction } from '../proto/ludicrouslink';

function activeCanvas(container: HTMLElement | null): HTMLCanvasElement | null {
    if (!container) return null;
    const canvases = Array.from(container.querySelectorAll('canvas'));
    for (let i = canvases.length - 1; i >= 0; i--) {
        if (canvases[i].offsetParent !== null) return canvases[i];
    }
    return canvases[0] ?? null;
}

function contentPoint(canvas: HTMLCanvasElement, clientX: number, clientY: number): { x: number; y: number } | null {
    const rect = canvas.getBoundingClientRect();
    if (rect.width <= 0 || rect.height <= 0) return null;
    let contentLeft = rect.left;
    let contentTop = rect.top;
    let contentW = rect.width;
    let contentH = rect.height;
    if (canvas.width > 0 && canvas.height > 0) {
        const elementAspect = rect.width / rect.height;
        const videoAspect = canvas.width / canvas.height;
        if (videoAspect > elementAspect) {
            contentH = rect.width / videoAspect;
            contentTop = rect.top + (rect.height - contentH) / 2;
        } else if (videoAspect < elementAspect) {
            contentW = rect.height * videoAspect;
            contentLeft = rect.left + (rect.width - contentW) / 2;
        }
    }
    const x = (clientX - contentLeft) / contentW;
    const y = (clientY - contentTop) / contentH;
    if (x < 0 || y < 0 || x > 1 || y > 1) return null;
    return { x, y };
}

function sendTouch(ws: WebSocket, action: TouchAction, x: number, y: number) {
    const builder = new flatbuffers.Builder(128);
    const pressure = action === TouchAction.Up || action === TouchAction.Cancel ? 0 : 1;
    const touch = TouchEvent.createTouchEvent(builder, action, 0, x, y, pressure);
    const msg = ClientMessage.createClientMessage(builder, ClientPayload.TouchEvent, touch);
    builder.finish(msg);
    ws.send(builder.asUint8Array());
}

function withPairToken(url: string, token: string): string {
    const trimmed = token.trim();
    if (!trimmed) return url;
    const parsed = new URL(url);
    parsed.searchParams.set('token', trimmed);
    return parsed.toString();
}

export const StreamViewer: React.FC = () => {
    const canvasRef = useRef<HTMLCanvasElement>(null);
    const containerRef = useRef<HTMLDivElement>(null);
    const decoderRef = useRef<H264VideoDecoder | TinyH264Decoder | null>(null);
    const wsRef = useRef<WebSocket | null>(null);
    const activePointerRef = useRef<number | null>(null);
    const lastPointRef = useRef<{ x: number; y: number } | null>(null);
    const lastMoveSentRef = useRef(0);

    const isWebCodecsSupported = typeof VideoDecoder !== 'undefined';

    // FPS and Latency tracking
    const frameCountRef = useRef(0);
    const lastFpsUpdateRef = useRef(Date.now());
    const lastFrameTimeRef = useRef(0);

    const [isConnected, setIsConnected] = useState(false);
    const [wsUrl, setWsUrl] = useState('ws://localhost:8080/ws');
    const [pairToken, setPairToken] = useState(() => {
        try {
            return localStorage.getItem('ludicrouslink.pairToken') ?? '';
        } catch {
            return '';
        }
    });
    const [fps, setFps] = useState(0);
    const [latency, setLatency] = useState<string>('-');
    const [status, setStatus] = useState('Disconnected');
    const [controlsVisible, setControlsVisible] = useState(true);
    const [logs, setLogs] = useState<Array<{ time: string, msg: string, type: 'info' | 'error' | 'warn' }>>([]);
    const logsEndRef = useRef<HTMLDivElement>(null);
    const hideTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

    const addLog = useCallback((msg: string, type: 'info' | 'error' | 'warn' = 'info') => {
        const time = new Date().toLocaleTimeString().split(' ')[0]; // HH:MM:SS
        setLogs(prev => [...prev.slice(-49), { time, msg, type }]); // Keep last 50
    }, []);

    // Scroll to bottom of logs
    useEffect(() => {
        if (logsEndRef.current) {
            logsEndRef.current.scrollIntoView({ behavior: 'smooth' });
        }
    }, [logs]);

    // Auto-hide controls after 4 seconds of inactivity while streaming
    const resetHideTimer = useCallback(() => {
        if (hideTimerRef.current) clearTimeout(hideTimerRef.current);
        setControlsVisible(true);
        hideTimerRef.current = setTimeout(() => {
            if (wsRef.current?.readyState === WebSocket.OPEN) {
                setControlsVisible(false);
            }
        }, 4000);
    }, []);

    const emitTouch = useCallback((action: TouchAction, x: number, y: number) => {
        const ws = wsRef.current;
        if (!ws || ws.readyState !== WebSocket.OPEN) return;
        sendTouch(ws, action, x, y);
    }, []);

    const handlePointerDown = useCallback((e: React.PointerEvent) => {
        const target = e.target as HTMLElement;
        if (target.closest('.control-bar, .hud-overlay, .debug-overlay, button, input')) return;
        const container = containerRef.current;
        const canvas = activeCanvas(container);
        const top = container?.getBoundingClientRect().top ?? 0;
        if (!canvas || (!controlsVisible && e.clientY - top < 56)) {
            setControlsVisible((v) => !v);
            resetHideTimer();
            return;
        }
        const point = contentPoint(canvas, e.clientX, e.clientY);
        if (!point) {
            setControlsVisible((v) => !v);
            resetHideTimer();
            return;
        }
        e.preventDefault();
        e.currentTarget.setPointerCapture(e.pointerId);
        activePointerRef.current = e.pointerId;
        lastPointRef.current = point;
        lastMoveSentRef.current = performance.now();
        emitTouch(TouchAction.Down, point.x, point.y);
    }, [controlsVisible, emitTouch, resetHideTimer]);

    const handlePointerMove = useCallback((e: React.PointerEvent) => {
        if (activePointerRef.current !== e.pointerId) return;
        const canvas = activeCanvas(containerRef.current);
        if (!canvas) return;
        const now = performance.now();
        if (now - lastMoveSentRef.current < 32) return;
        const point = contentPoint(canvas, e.clientX, e.clientY);
        if (!point) return;
        e.preventDefault();
        lastMoveSentRef.current = now;
        lastPointRef.current = point;
        emitTouch(TouchAction.Move, point.x, point.y);
    }, [emitTouch]);

    const endPointer = useCallback((e: React.PointerEvent, action: TouchAction) => {
        if (activePointerRef.current !== e.pointerId) return;
        const canvas = activeCanvas(containerRef.current);
        const point = (canvas ? contentPoint(canvas, e.clientX, e.clientY) : null) ?? lastPointRef.current;
        activePointerRef.current = null;
        lastPointRef.current = null;
        if (point) emitTouch(action, point.x, point.y);
    }, [emitTouch]);

    const connect = useCallback((url: string) => {
        if (wsRef.current) return;

        try {
            try {
                localStorage.setItem('ludicrouslink.pairToken', pairToken);
            } catch {
                // The car browser may block storage. The token is still sent this session.
            }
            const target = withPairToken(url, pairToken);
            setStatus('Connecting...');
            const ws = new WebSocket(target);
            ws.binaryType = 'arraybuffer'; // Receive binary FlatBuffer messages
            wsRef.current = ws;
            let opened = false;

            ws.onopen = async () => {
                opened = true;
                console.log('WebSocket connected');
                setIsConnected(true);
                setStatus('Connected');
            };

            ws.onmessage = async (event) => {
                try {
                    if (!(event.data instanceof ArrayBuffer)) return;

                    const buf = new flatbuffers.ByteBuffer(new Uint8Array(event.data));
                    const msg = ServerMessage.getRootAsServerMessage(buf);

                    switch (msg.payloadType()) {
                        case ServerPayload.CodecInfo: {
                            const codecInfo = msg.payload(new CodecInfo()) as CodecInfo;
                            if (!codecInfo) break;
                            const sps = codecInfo.spsArray();
                            const pps = codecInfo.ppsArray();
                            console.log('Received codec info: SPS', sps?.length, 'bytes, PPS', pps?.length, 'bytes');
                            addLog(`Codec Info: SPS=${sps?.length}B, PPS=${pps?.length}B`, 'info');

                            if (sps && pps && !decoderRef.current && containerRef.current) {
                                if (isWebCodecsSupported && canvasRef.current) {
                                    let hardware: H264VideoDecoder | null = null;
                                    try {
                                        hardware = new H264VideoDecoder(canvasRef.current);
                                        await hardware.init(sps, pps);
                                        decoderRef.current = hardware;
                                        addLog('Using WebCodecs decoder', 'info');
                                    } catch (err) {
                                        hardware?.close();
                                        addLog(`WebCodecs unavailable, using TinyH264: ${err}`, 'warn');
                                        canvasRef.current.style.display = 'none';
                                    }
                                }
                                if (!decoderRef.current) {
                                    const tinyDecoder = new TinyH264Decoder(containerRef.current);
                                    tinyDecoder.onLog = (msg, type) => {
                                        console.log(`[TinyH264] ${msg}`);
                                        addLog(msg, type);
                                    };
                                    await tinyDecoder.init(sps, pps);
                                    decoderRef.current = tinyDecoder;
                                }
                            }
                            break;
                        }
                        case ServerPayload.VideoFrame: {
                            const frame = msg.payload(new VideoFrame()) as VideoFrame;
                            if (!frame || !decoderRef.current) break;
                            const h264Data = frame.dataArray();
                            if (h264Data) {
                                await decoderRef.current.decode(h264Data, frame.keyFrame());
                                frameCountRef.current++;
                                lastFrameTimeRef.current = Date.now();
                            }
                            break;
                        }
                    }
                } catch (e) {
                    console.error("Error processing message", e);
                    addLog(`Error processing message: ${e}`, 'error');
                }
            };

            ws.onclose = () => {
                const refused = !opened;
                const reason = refused ? 'Connection refused. Check the pairing token.' : 'WebSocket closed';
                console.log(reason);
                addLog(reason, refused ? 'error' : 'warn');
                setIsConnected(false);
                setStatus(refused ? 'Pairing failed' : 'Disconnected');
                wsRef.current = null;
                if (decoderRef.current) {
                    decoderRef.current.close();
                    decoderRef.current = null;
                }
            };

            ws.onerror = (e) => {
                console.error("WebSocket error", e);
                addLog(`WebSocket error`, 'error');
                setStatus('Error');
            }

        } catch (e) {
            console.error("Connection failed", e);
            setStatus('Connection Failed');
        }
    }, [addLog, isWebCodecsSupported, pairToken]);

    const disconnect = useCallback(() => {
        if (wsRef.current) {
            wsRef.current.close();
            wsRef.current = null;
        }
    }, []);

    const toggleFullscreen = useCallback(() => {
        const container = document.querySelector('.stream-container');
        if (!document.fullscreenElement && container) {
            container.requestFullscreen();
        } else {
            document.exitFullscreen();
        }
    }, []);

    const takeScreenshot = useCallback(() => {
        const canvas = activeCanvas(containerRef.current) ?? canvasRef.current;
        if (!canvas) return;
        canvas.toBlob((blob) => {
            if (!blob) return;
            const url = URL.createObjectURL(blob);
            const a = document.createElement('a');
            a.href = url;
            a.download = `ludicrouslink-${Date.now()}.jpg`;
            a.click();
            URL.revokeObjectURL(url);
        }, 'image/jpeg', 0.95);
    }, []);

    // Metrics loop
    useEffect(() => {
        const interval = setInterval(() => {
            const now = Date.now();
            const elapsed = now - lastFpsUpdateRef.current;

            if (elapsed >= 1000) {
                const currentFps = Math.round((frameCountRef.current * 1000) / elapsed);
                setFps(currentFps);
                frameCountRef.current = 0;
                lastFpsUpdateRef.current = now;
            }

            if (wsRef.current && wsRef.current.readyState === WebSocket.OPEN && lastFrameTimeRef.current > 0) {
                const currentLatency = now - lastFrameTimeRef.current;
                setLatency(`${currentLatency}ms`);
            } else {
                setLatency('-');
            }

        }, 100);

        return () => clearInterval(interval);
    }, []);

    // Auto-detect WebSocket URL
    useEffect(() => {
        if (window.location.protocol.startsWith('http')) {
            const wsProtocol = window.location.protocol === 'https:' ? 'wss:' : 'ws:';
            if (window.location.port === '5173') {
                setWsUrl(`ws://${window.location.hostname}:8080/ws`);
            } else {
                setWsUrl(`${wsProtocol}//${window.location.host}/ws`);
            }
        }
    }, []);

    return (
        <div className={`stream-container ${controlsVisible ? '' : 'controls-hidden'}`}>
            <div
                className="video-wrapper"
                ref={containerRef}
                onPointerDown={handlePointerDown}
                onPointerMove={handlePointerMove}
                onPointerUp={(e) => endPointer(e, TouchAction.Up)}
                onPointerCancel={(e) => endPointer(e, TouchAction.Cancel)}
            >
                {isWebCodecsSupported && (
                    <canvas ref={canvasRef} className="video-canvas" />
                )}
                {!isConnected && (
                    <div className="no-signal-overlay">
                        <div className="signal-icon" />
                        <p>No Signal</p>
                    </div>
                )}
            </div>

            {/* Debug Overlay */}
            {logs.length > 0 && (
                <div className="debug-overlay">
                    {logs.map((L, i) => (
                        <div key={i} className={`debug-entry ${L.type}`}>
                            <span style={{ opacity: 0.5 }}>[{L.time}]</span> {L.msg}
                        </div>
                    ))}
                    <div ref={logsEndRef} />
                </div>
            )}

            <Controls
                isConnected={isConnected}
                onConnect={connect}
                onDisconnect={disconnect}
                onFullscreen={toggleFullscreen}
                onScreenshot={takeScreenshot}
                wsUrl={wsUrl}
                setWsUrl={setWsUrl}
                pairToken={pairToken}
                setPairToken={setPairToken}
                fps={fps}
                latency={latency}
                status={status}
            />
        </div>
    );
};
