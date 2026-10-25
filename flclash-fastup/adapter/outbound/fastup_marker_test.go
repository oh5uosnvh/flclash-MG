package outbound

import (
	"testing"

	"github.com/metacubex/mihomo/transport/trojan"
)

// The marker only selects the FastUP handshake; it must never reach the key
// derivation, otherwise the gateway derives a different key and drops the
// stream (verified against a live server).
func TestFastupMarkerIsNotPartOfTheKey(t *testing.T) {
	const bare = "b95ea002-0b56-408c-b441-6996477764b7"
	const mpw = "nya20241209"
	if got, want := fastupPassword(bare+"#fastup"), bare; got != want {
		t.Fatalf("marker not stripped: %q", got)
	}
	if got := fastupPassword(bare); got != bare {
		t.Fatalf("plain password changed: %q", got)
	}
	marked := trojan.Key(FastUPKey(fastupPassword(bare+"#fastup"), mpw))
	plain := trojan.Key(FastUPKey(bare, mpw))
	if marked != plain {
		t.Fatal("marked and plain passwords derive different keys")
	}
}

func TestFastupRequiresExplicitSuffix(t *testing.T) {
	for _, marked := range []bool{false, true} {
		password := "test-password"
		if marked {
			password += "#fastup"
		}
		proxy, err := NewTrojan(TrojanOption{Server: "127.0.0.1", Port: 443, Password: password, Mpw: "private-salt"})
		if err != nil {
			t.Fatal(err)
		}
		want := trojan.Key("test-password")
		if marked {
			want = trojan.Key(FastUPKey("test-password", "private-salt"))
		}
		if proxy.hexPassword != want {
			t.Fatal("incorrect marker-gated key")
		}
		if !marked && proxy.option.ClientFingerprint != "" {
			t.Fatal("unmarked Trojan fingerprint changed")
		}
		if marked && proxy.option.ClientFingerprint != "chrome" {
			t.Fatal("marked FastUP fingerprint missing")
		}
	}
}
