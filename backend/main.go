package main

import (
	"context"
	"crypto/tls"
	"flag"
	"fmt"
	"log"
	"ludicrouslink/backend/pkg/discovery"
	"ludicrouslink/backend/pkg/hub"
	"ludicrouslink/backend/pkg/pair"
	"net/http"
	"os"
	"strings"

	"github.com/gorilla/websocket"
)

var (
	httpPort = flag.Int("http", 8080, "HTTP server port (viewer /ws and publisher /publish)")
	tlsCert  = flag.String("cert", "", "Path to TLS certificate file")
	tlsKey   = flag.String("key", "", "Path to TLS private key file")
	token    = flag.String("token", "", "Pairing token for /ws and /publish. Defaults to LUDICROUSLINK_TOKEN. Empty disables pairing.")
)

func main() {
	flag.Parse()
	if *token == "" {
		*token = os.Getenv("LUDICROUSLINK_TOKEN")
	}
	*token = pair.Normalize(*token)
	if *token == "" {
		log.Printf("pairing token is not set; /ws and /publish are open")
	} else {
		log.Printf("pairing token required for /ws and /publish")
	}

	addr := fmt.Sprintf(":%d", *httpPort)

	// 1. Initialize Hub
	h := hub.NewHub()
	go h.Run()

	// 4. Start HTTP Server
	// Serve static files from "public" directory (where frontend build is copied)
	// Get absolute path to public dir

	// In development or production, we expect "public" to be in CWD
	fs := http.FileServer(http.Dir("./public"))
	http.Handle("/", fs)

	http.HandleFunc("/ws", func(w http.ResponseWriter, r *http.Request) {
		serveWs(h, w, r)
	})

	http.HandleFunc("/publish", func(w http.ResponseWriter, r *http.Request) {
		servePublisher(h, w, r)
	})

	// Advertise the HTTP port. Android connects to ws://host:port/publish.
	go discovery.StartDiscovery(context.Background(), *httpPort)

	if *tlsCert != "" && *tlsKey != "" {
		// Verify files exist
		if _, err := os.Stat(*tlsCert); os.IsNotExist(err) {
			log.Fatalf("TLS certificate file not found: %s", *tlsCert)
		}
		if _, err := os.Stat(*tlsKey); os.IsNotExist(err) {
			log.Fatalf("TLS key file not found: %s", *tlsKey)
		}

		server := &http.Server{
			Addr: addr,
			TLSConfig: &tls.Config{
				MinVersion: tls.VersionTLS12,
			},
		}

		log.Printf("HTTPS Server started on %s (TLS 1.2+)", addr)
		err := server.ListenAndServeTLS(*tlsCert, *tlsKey)
		if err != nil {
			log.Fatal("ListenAndServeTLS: ", err)
		}
	} else {
		log.Printf("HTTP Server started on %s", addr)
		err := http.ListenAndServe(addr, nil)
		if err != nil {
			log.Fatal("ListenAndServe: ", err)
		}
	}
}

var upgrader = websocket.Upgrader{
	ReadBufferSize:  1024,
	WriteBufferSize: 1024 * 1024, // 1MB buffer for video
	CheckOrigin: func(r *http.Request) bool {
		return true // Allow all origins for now (development)
	},
}

func serveWs(h *hub.Hub, w http.ResponseWriter, r *http.Request) {
	if !authorized(w, r) {
		return
	}
	conn, err := upgrader.Upgrade(w, r, nil)
	if err != nil {
		log.Println(err)
		return
	}
	client := &hub.Client{
		Hub:  h,
		Conn: conn,
		Send: make(chan []byte, 2),
		OnMessage: func(data []byte) {
			h.HandleViewerMessage(data)
		},
	}
	client.Hub.Register(client)

	// Allow collection of memory referenced by the caller by doing all work in
	// new goroutines.
	go client.WritePump()
	go client.ReadPump()
}

func servePublisher(h *hub.Hub, w http.ResponseWriter, r *http.Request) {
	if !authorized(w, r) {
		return
	}
	conn, err := upgrader.Upgrade(w, r, nil)
	if err != nil {
		log.Println(err)
		return
	}
	client := &hub.Client{
		Hub:  h,
		Conn: conn,
		Send: make(chan []byte, 2),
		OnMessage: func(data []byte) {
			h.HandlePublisherMessage(data)
		},
	}
	client.Unregister = func() {
		h.UnregisterPublisher(client)
	}

	h.RegisterPublisher(client)

	go client.WritePump()
	go client.ReadPump()
}

func authorized(w http.ResponseWriter, r *http.Request) bool {
	if pair.Equal(*token, presentedToken(r)) {
		return true
	}
	log.Printf("rejected %s from %s: pairing token", r.URL.Path, r.RemoteAddr)
	http.Error(w, "pairing token required", http.StatusUnauthorized)
	return false
}

func presentedToken(r *http.Request) string {
	if q := r.URL.Query().Get("token"); q != "" {
		return q
	}
	header := r.Header.Get("Authorization")
	const prefix = "Bearer "
	if len(header) >= len(prefix) && strings.EqualFold(header[:len(prefix)], prefix) {
		return strings.TrimSpace(header[len(prefix):])
	}
	return ""
}
