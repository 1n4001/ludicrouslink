package pair

import (
	"crypto/subtle"
	"strings"
	"unicode"
)

// Normalize strips spaces and dashes and uppercases a pairing token.
// Comparison ignores how the token was typed on the phone or the car keyboard.
func Normalize(token string) string {
	var b strings.Builder
	b.Grow(len(token))
	for _, r := range token {
		if r == '-' || unicode.IsSpace(r) {
			continue
		}
		b.WriteRune(unicode.ToUpper(r))
	}
	return b.String()
}

// Equal reports whether got matches the configured token.
// An empty expected token means pairing is off and every caller is accepted.
func Equal(expected, got string) bool {
	want := Normalize(expected)
	if want == "" {
		return true
	}
	have := Normalize(got)
	if len(have) != len(want) {
		return false
	}
	return subtle.ConstantTimeCompare([]byte(have), []byte(want)) == 1
}
