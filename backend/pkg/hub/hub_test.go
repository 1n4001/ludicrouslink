package hub

import "testing"

func TestEnqueueKeepsLatestFrame(t *testing.T) {
	c := &Client{Send: make(chan []byte, 1)}
	c.Send <- []byte("old")

	enqueue(c, []byte("new"))

	got := <-c.Send
	if string(got) != "new" {
		t.Fatalf("got %q, want newest frame", got)
	}
	select {
	case extra := <-c.Send:
		t.Fatalf("unexpected extra frame %q", extra)
	default:
	}
}

func TestSetCodecInfoCopies(t *testing.T) {
	h := NewHub()
	sps := []byte{1, 2, 3}
	pps := []byte{4, 5}
	h.SetCodecInfo(sps, pps)
	sps[0] = 9
	pps[0] = 9

	h.mu.RLock()
	defer h.mu.RUnlock()
	if h.sps[0] != 1 || h.pps[0] != 4 {
		t.Fatal("codec info aliased the caller buffer")
	}
}
