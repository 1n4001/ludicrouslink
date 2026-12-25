# CLAUDE.md

Guidance for working in this repository. This describes the code that actually runs.

## What this is

LudicrousLink streams an Android screen to a browser on the LAN.

Audio is intentionally not streamed. The car already plays audio over Bluetooth. Do not add an audio encoder, Opus pipeline, or AudioPlaybackCapture path unless asked.

## Live path

```
MediaProjection → VirtualDisplay → MediaCodec H.264
  → WebSocket ws://host:8080/publish
  → FlatBuffer ServerMessage { CodecInfo | VideoFrame }
  → Go hub broadcasts the same bytes to ws://host:8080/ws
  → Browser WebCodecs VideoDecoder, TinyH264 only if VideoDecoder is absent
  → canvas

Browser pointer events
  → FlatBuffer ClientMessage { TouchEvent } normalized 0..1
  → hub forwards to the publisher
  → TouchInjectionService accessibility gestures
```

Default port is **8080** for both the viewer and the publisher. mDNS type is `_ludicrouslink._tcp` on that port. Do not reintroduce port 8888 or `_http._tcp`.

`-token` or `LUDICROUSLINK_TOKEN` gates `/ws` and `/publish`. The HTML page stays open so the token can be typed. An empty token leaves the sockets open for local development. Do not put the token in mDNS. Compare it with `pkg/pair`. Dashes and case are ignored.

The Pi gateway must not `Wants=network-online.target`. That waits for the phone tether and adds tens of seconds at car power-on. NAT is applied when the USB gadget appears. Fast-boot settings live in `pi/fast-boot.sh`.

## Where the code is

- Android publisher: `ludicrouslinkAndroid/.../WebSocketStreamer.kt`, `ScreenService.kt`, `MainActivity.kt`, `ServiceDiscovery.kt`, `TouchInjectionService.kt`
- Go hub: `backend/main.go`, `backend/pkg/hub/hub.go`, `backend/pkg/discovery/mdns.go`
- Browser: `frontend/src/components/StreamViewer.tsx`, `frontend/src/services/H264Decoder.ts`, `frontend/src/services/TinyH264Decoder.ts`
- Schema: `proto/ludicrouslink.fbs`

`MediaCodecStreamer.kt` and `backend/pkg/mpegts` are the abandoned TCP transport. Do not wire them back up.

## Build

```bash
./gradlew runBackend
./gradlew :ludicrouslinkAndroid:app:assembleDebug
cd backend && go test ./...
cd frontend && npm run build
```

## Foreground service

`ScreenService` must call `startForeground` at the start of `onStartCommand`. Idle uses `specialUse`. Switch to `mediaProjection` before `getMediaProjection()`.

## Hub rules

- Copy SPS/PPS before storing them. The websocket buffer is reused.
- Viewer queues are short. Drop stale frames. Do not disconnect a viewer because the queue is full.
- Close a client's send channel only once (`closeSend`).

## Docs

`README.md`, `docs/architecture.md`, `docs/getting-started.md`, `docs/configuration.md`, `docs/pi-tesla.md`, and `docs/components/` match this design. The Pi scripts in `pi/` publish the viewer at `100.64.0.1:8080` and NAT the Tesla Wi-Fi out the phone's USB tether. Anything marked **Historical**, including `prototyping/pi-gateway/`, describes the deleted RTMP/GStreamer or MPEG-TS gateway. Do not "fix" the live code to match those pages.
