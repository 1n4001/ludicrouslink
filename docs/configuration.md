# Configuration

The server is configured with flags.

| Flag | Default | Description |
|------|---------|-------------|
| `-http` | `8080` | HTTP port. Serves the UI, `/ws` (viewers), and `/publish` (phone). |
| `-cert` | empty | TLS certificate. Requires `-key`. |
| `-key` | empty | TLS private key. |
| `-token` | `LUDICROUSLINK_TOKEN` | Pairing token required on `/ws` and `/publish`. Empty leaves those sockets open. |

The viewer page itself loads without the token, so the token can be typed there. The phone sends it as `?token=` on `/publish`. The browser does the same on `/ws`. Dashes, spaces, and case are ignored, so `abcd-efgh` and `ABCDEFGH` are the same token. A wrong token is rejected with HTTP 401 before the WebSocket upgrades.

```bash
./backend
./backend -http 9000
./backend -token ABCD-EFGH
./backend -cert cert.pem -key key.pem
```

With both cert and key the server speaks HTTPS with TLS 1.2 as the minimum. The page then uses `wss://`.

mDNS advertises `LudicrousLink Gateway._ludicrouslink._tcp.local` on the `-http` port. The Android app browses that type and fills the address field.

There is no `-tcp` flag. Streaming is the WebSocket on the HTTP port.
