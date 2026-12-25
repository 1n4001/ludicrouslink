package pair

import "testing"

func TestNormalizeStripsDashAndCase(t *testing.T) {
	if got := Normalize(" abcd-efgh "); got != "ABCDEFGH" {
		t.Fatalf("got %q", got)
	}
}

func TestEqual(t *testing.T) {
	if !Equal("ABCD-EFGH", "abcdefgh") {
		t.Fatal("expected match")
	}
	if Equal("ABCD-EFGH", "ABCD-EFGX") {
		t.Fatal("expected mismatch")
	}
	if !Equal("", "anything") {
		t.Fatal("empty expected token disables pairing")
	}
	if Equal("ABCD-EFGH", "") {
		t.Fatal("missing token must not match")
	}
}
