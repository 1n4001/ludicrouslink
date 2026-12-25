# Backend

Go module in `backend/`. It does not decode video. It copies FlatBuffer frames from the phone to browsers.

## Files

```
backend/
├── main.go
└── pkg/
    ├── hub/hub.go           # viewers, one publisher, codec cache
    └── discovery/mdns.go    # _ludicrouslink._tcp
```

`pkg/mpegts` is unused.

## Endpoints

| Path | Role |
|------|------|
| `/` | Built frontend from `./public` |
| `/publish` | One Android publisher. A new connection replaces the old one. |
| `/ws` | Any number of viewers |

`/publish` messages are broadcast as-is. If the payload is `CodecInfo`, the hub keeps its own copy of SPS and PPS and sends that to a viewer when they connect.

Viewer send queues are two frames deep. If a browser falls behind, older queued frames are dropped so latency does not grow. A slow viewer is not disconnected for that.

## Run

```bash
cd backend && go run .
cd backend && go test ./...
```

The Gradle task `runBackend` builds the frontend first and then this server.
