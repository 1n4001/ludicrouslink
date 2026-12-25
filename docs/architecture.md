# Architecture

LudicrousLink is a phone, a Go fan-out, and a browser. Audio is not in this pipeline. The car plays it over Bluetooth.

```mermaid
sequenceDiagram
    participant Phone as Android
    participant Hub as Go :8080
    participant View as Browser

    Phone->>Phone: MediaProjection to H.264
    Phone->>Hub: /publish CodecInfo and VideoFrame
    Hub->>View: /ws same FlatBuffer bytes
    View->>View: WebCodecs or TinyH264 to canvas
    View->>Hub: /ws TouchEvent
    Hub->>Phone: forwarded ClientMessage
    Phone->>Phone: Accessibility gesture
```

## Messages

Defined in `proto/ludicrouslink.fbs`. WebSocket frames are binary FlatBuffers, not JSON.

| Direction | Message | Payload |
|-----------|---------|---------|
| Phone to hub to browser | `ServerMessage` | `CodecInfo` (SPS/PPS) or `VideoFrame` (Annex-B H.264, key flag, PTS) |
| Browser to hub to phone | `ClientMessage` | `TouchEvent` with action and x/y in 0..1 of the video picture |

The hub caches a **copy** of SPS/PPS and sends it to a viewer that connects mid-stream. The viewer still waits for the next IDR before decoding.

## Ports and discovery

| Socket | Port | Who |
|--------|------|-----|
| HTTP, viewer `/ws`, publisher `/publish` | 8080 (`-http`) | Go |
| mDNS `_ludicrouslink._tcp` | same as `-http` | Go advertises, Android NSD resolves |

There is no separate TCP stream port.

## What is not running

Older docs describe RTMP, nginx, GStreamer, or an MPEG-TS TCP listener. Those programs are gone. `backend/pkg/mpegts` and `MediaCodecStreamer.kt` are leftover from the TCP experiment and are not started.
