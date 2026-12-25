# Android app

Kotlin app in `ludicrouslinkAndroid`. It captures the screen, encodes H.264, and publishes FlatBuffers. It does not capture audio.

## Files

```
com/cesicorp/ludicrouslink/
├── MainActivity.kt            # Address, quality, permissions, mDNS result
├── ScreenService.kt           # Foreground service
├── WebSocketStreamer.kt       # MediaCodec and /publish
├── ServiceDiscovery.kt        # NSD browse for _ludicrouslink._tcp
└── TouchInjectionService.kt   # Accessibility gestures
```

`MediaCodecStreamer.kt` is the unused TCP encoder. The service starts `WebSocketStreamer`.

## Capture

`MainActivity` starts `ScreenService` and that service calls `startForeground` immediately (`specialUse` until capture). After the user grants projection, the service switches to `mediaProjection` and only then calls `getMediaProjection()`.

`WebSocketStreamer` opens `ws://host:port/publish`, sends `CodecInfo` from the encoder's SPS/PPS, then one `VideoFrame` per buffer. Quality presets are 480p / 1 Mbps, 720p / 2 Mbps, and 1080p / 4 Mbps, Baseline, IDR about once a second.

## Discovery

`ServiceDiscovery` browses `_ludicrouslink._tcp`. A hit is shown under the address field. An empty field is filled in. The default port if the user types only a host is 8080.

## Touch

`TouchInjectionService` must be enabled in system accessibility settings. It tracks Down, Move, and Up as one continued gesture. Coordinates are 0..1 across the video picture, mapped onto the phone display.
