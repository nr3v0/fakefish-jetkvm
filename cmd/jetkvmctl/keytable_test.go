package main

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"testing"

	"github.com/nr3v0/go-device-clients/jetkvm"
)

// The key names exist twice: in the Go client (this provider) and in the shell library of the
// core (fakefish-ipmi/lib/fakefish-lib.sh: ff_key_steps), which the NanoKVM and PiKVM providers
// use. This test feeds the same tokens to both and fails when they disagree.
func TestKeyTableMatchesShellLibrary(t *testing.T) {
	lib := os.Getenv("FAKEFISH_LIB")
	if lib == "" {
		lib, _ = filepath.Abs("../../../fakefish-ipmi/lib/fakefish-lib.sh")
	}
	if _, err := os.Stat(lib); err != nil {
		t.Skipf("shell library not found at %s (set FAKEFISH_LIB)", lib)
	}
	tokens := []string{"Enter", "Return", "Esc", "Escape", "Backspace", "Tab", "Space", "Insert", "Home", "PageUp",
		"Delete", "Del", "End", "PageDown", "Right", "Left", "Down", "Up", "KpDelete", "KpDel", "KpEnter", "0x63", "0xE8"}
	for c := 'a'; c <= 'z'; c++ {
		tokens = append(tokens, string(c))
	}
	for i := 0; i <= 9; i++ {
		tokens = append(tokens, strconv.Itoa(i))
	}
	for i := 1; i <= 12; i++ {
		tokens = append(tokens, "F"+strconv.Itoa(i))
	}
	for _, m := range []string{"Ctrl", "Control", "Shift", "Alt", "Meta", "Win", "Super", "RCtrl", "RShift", "RAlt", "AltGr", "RMeta"} {
		tokens = append(tokens, m+"+a")
	}
	// Grammar: chords, repeats, waits, and names that end in "x<digits>" or contain an x.
	tokens = append(tokens, "Ctrl+Alt+Delete", "Downx3", "x", "xx2", "F1x2", "wait:1500", "Shift+ax2", "0x63x2")

	// go-device-clients up to v0.1.0 reads "0x63" as the key "0" 63 times (fixed after it).
	// Until this repository requires the fixed release, leave that token out here.
	if st, _ := jetkvm.ParseSequence([]string{"0x63"}); len(st) != 1 {
		t.Log("this go-device-clients still splits 0x63 into a repeat: not comparing bare 0xNN tokens with decimal digits")
		kept := tokens[:0]
		for _, tok := range tokens {
			if tok != "0x63" {
				kept = append(kept, tok)
			}
		}
		tokens = kept
	}
	want, err := jetkvm.ParseSequence(tokens)
	if err != nil {
		t.Fatalf("Go parser: %v", err)
	}
	var wantLines []string
	for _, s := range want {
		if s.Wait > 0 {
			wantLines = append(wantLines, fmt.Sprintf("wait %d", s.Wait.Milliseconds()))
			continue
		}
		wantLines = append(wantLines, fmt.Sprintf("key %d %d", s.Modifier, s.Keys[0]))
	}
	script := `. "$1"; shift; ff_key_steps "$@"`
	out, err := exec.Command("bash", append([]string{"-c", script, "bash", lib}, tokens...)...).CombinedOutput()
	if err != nil {
		t.Fatalf("shell parser: %v\n%s", err, out)
	}
	got := strings.Split(strings.TrimSpace(string(out)), "\n")
	if len(got) != len(wantLines) {
		t.Fatalf("Go gives %d steps, the shell library %d", len(wantLines), len(got))
	}
	for i := range got {
		if got[i] != wantLines[i] {
			t.Errorf("step %d: Go %q, shell %q", i, wantLines[i], got[i])
		}
	}
	// Both must refuse what they do not know.
	for _, bad := range []string{"NoSuchKey", "Hyper+a", "wait:abc"} {
		if _, err := jetkvm.ParseSequence([]string{bad}); err == nil {
			t.Errorf("Go accepts %q", bad)
		}
		if exec.Command("bash", "-c", script, "bash", lib, bad).Run() == nil {
			t.Errorf("the shell library accepts %q", bad)
		}
	}
}
