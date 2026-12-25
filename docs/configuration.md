# Configuration

The server is configured with flags.

| Flag | Default | Description |
|------|---------|-------------|
| `-http` | `8080` | HTTP port. Serves the UI, `/ws` (viewers), and `/publish` (phone). |
| `-cert` | empty | TLS certificate. Requires `-key`. |
| `-key` | empty | TLS private key. |

```bash
./backend
./backend -http 9000
./backend -cert cert.pem -key key.pem
```

With both cert and key the server speaks HTTPS with TLS 1.2 as the minimum. The page then uses `wss://`.

mDNS advertises `LudicrousLink Gateway._ludicrouslink._tcp.local` on the `-http` port. The Android app browses that type and fills the address field.

There is no `-tcp` flag. Streaming is the WebSocket on the HTTP port.
