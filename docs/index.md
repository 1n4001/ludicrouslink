# LudicrousLink

**Low-latency Android screen streaming**

[![LudicrousLink CI](https://github.com/1n4001/ludicrouslink/actions/workflows/ci.yml/badge.svg)](https://github.com/1n4001/ludicrouslink/actions/workflows/ci.yml)

The phone encodes the screen as H.264 and pushes FlatBuffer messages to a Go server over WebSocket. Browsers on the same LAN decode that stream. Audio is left on the car's Bluetooth connection and is not carried here.

## Key features

- Direct H.264 forwarding, no second encode on the server
- One Go process for the UI, the publisher socket, and every viewer
- WebCodecs when the browser has `VideoDecoder`, TinyH264 otherwise
- mDNS type `_ludicrouslink._tcp` on the HTTP port
- Pointer events from the browser injected on the phone

## Layout

```
ludicrouslink/
├── ludicrouslinkAndroid/   # Kotlin capture, encode, touch
├── backend/                # Go hub
├── frontend/               # React viewer
├── proto/ludicrouslink.fbs
└── docs/
```

## Start here

| Topic | Page |
|-------|------|
| First run | [Getting Started](getting-started.md) |
| Tesla + phone tether | [Raspberry Pi](pi-tesla.md) |
| Data path | [Architecture](architecture.md) |
| Phone | [Android](components/android.md) |
| Server | [Backend](components/backend.md) |
| Browser | [Frontend](components/frontend.md) |
| Flags | [Configuration](configuration.md) |

Pages elsewhere in this folder that are marked **Historical** describe removed RTMP or MPEG-TS designs. They are not the current system.
