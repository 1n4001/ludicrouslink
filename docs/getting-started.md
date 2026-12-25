# Getting Started

## Prerequisites

| Component | Requirement |
|-----------|-------------|
| Android | Android 12+ (minSdk 31) |
| Java | JDK 17+ |
| Go | 1.22+ |
| Node.js | 20+ (optional; Gradle can install it) |

## Server

```bash
./gradlew runBackend
```

That builds the frontend, copies it to `backend/public/`, and listens on port **8080**.

Open <http://localhost:8080> and press Connect.

## Phone

```bash
./gradlew :ludicrouslinkAndroid:app:installDebug
```

The phone and the computer must be on the same LAN.

1. Start the app. If mDNS finds the gateway, the address field fills in. Otherwise enter `host:8080`.
2. Pick a quality and start streaming. Accept the screen-capture prompt.
3. For touch control, enable LudicrousLink under Settings, Accessibility.

A host with no port uses **8080**, which is the HTTP server. The old TCP port 8888 is not used.

Audio is not streamed. The car plays it over Bluetooth.
