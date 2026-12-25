# LudicrousLink - Low-Latency Android Screen Streaming

[![LudicrousLink CI](https://github.com/1n4001/ludicrouslink/actions/workflows/ci.yml/badge.svg)](https://github.com/1n4001/ludicrouslink/actions/workflows/ci.yml)

Streams an Android screen to a browser on the local network. The phone encodes H.264 and pushes FlatBuffer messages over WebSocket. A Go process fans those bytes out to browsers. Audio is not part of this path: playback stays on the car's Bluetooth connection.

## Quick Start

### Prerequisites
- **Android**: Android 12+ (minSdk 31)
- **Host**: Windows/Linux/macOS with:
  - Java 17+ (for Gradle)
  - Go 1.22+
  - Node.js 24+ (optional, Gradle can manage it)

### Running the Server

```bash
./gradlew runBackend
```

This builds the React frontend, copies it to `backend/public/`, and runs the Go server.

Open **http://localhost:8080**. The viewer socket is `ws://<host>:8080/ws`. The phone publishes to `ws://<host>:8080/publish`.

### Android App

```bash
./gradlew :ludicrouslinkAndroid:app:installDebug
```

Enter `host:8080`, or leave the field empty and tap a discovered gateway. Grant screen capture. For remote touch, also enable LudicrousLink under Settings, Accessibility.

### Raspberry Pi and a Tesla

```bash
sudo ./pi/setup.sh
```

The Pi's Wi-Fi is an access point at **100.64.0.1** (the Tesla browser will not open a `192.168` address). The phone is USB-ethernet-tethered into the Pi, and the car's traffic is NATed out that link. Setup prints a pairing token; the phone and the browser both send it before a socket is accepted. Audio stays on Bluetooth. Steps for the phone and the car are in [docs/pi-tesla.md](docs/pi-tesla.md).

## System Architecture

```mermaid
sequenceDiagram
    participant Phone as Android MediaCodec
    participant Hub as Go hub :8080
    participant View as Browser /ws

    Phone->>Hub: ws://host:8080/publish ServerMessage
    Note over Phone,Hub: CodecInfo then VideoFrame FlatBuffers
    Hub->>View: same bytes, plus cached SPS/PPS for late viewers
    View->>View: WebCodecs, or TinyH264 if VideoDecoder is missing
```

- **Android** captures with MediaProjection, encodes H.264, and sends `CodecInfo` / `VideoFrame` FlatBuffers.
- **Go** serves the UI, accepts one publisher on `/publish`, and broadcasts to `/ws`. It advertises `_ludicrouslink._tcp` on the HTTP port.
- **Browser** prefers the WebCodecs `VideoDecoder`. TinyH264 is the fallback. Pointer events go back as `ClientMessage` / `TouchEvent`.

There is no TCP MPEG-TS listener and no RTMP gateway. `backend/pkg/mpegts` and `MediaCodecStreamer.kt` are the previous transport and are not started.

## Project Structure

```
ludicrouslink/
├── ludicrouslinkAndroid/     # Android application (Kotlin)
├── frontend/                 # Web client (React, Vite, TypeScript)
├── backend/                  # Gateway (Go)
├── proto/ludicrouslink.fbs   # FlatBuffers schema
├── pi/                       # Tesla access point, USB-tether NAT
└── docs/                     # MkDocs. Pages marked Historical are not the live design.
```

## Development

```bash
cd frontend && npm run dev    # http://localhost:5173, socket defaults to :8080
cd backend && go run .        # http://localhost:8080
./gradlew :ludicrouslinkAndroid:app:assembleDebug
```

Flags: `-http` (default 8080), `-cert` and `-key` for TLS 1.2+.
