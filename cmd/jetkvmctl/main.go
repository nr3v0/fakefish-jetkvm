// jetkvmctl drives one JetKVM for the FakeFish scripts. It replaces the Rust
// jetkvm_client binary: one static executable, no GStreamer, and the password
// comes from the environment, never from the command line.
package main

import (
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"os"
	"strconv"
	"strings"
	"time"

	"github.com/nr3v0/go-device-clients/jetkvm"
)

const usage = `usage: jetkvmctl [flags] <command>

  status                      print On or Off (DC output, read from /metrics; no session)
  watts                       print the DC module's power draw
  power on|off|cycle          switch the DC output and wait until the device reports it
                              (cycle confirms the output went off before switching it on)
  media state                 print the virtual media state as JSON
  media list                  print the files in the device's image storage as JSON
  media mount-url <url>       mount an ISO straight from an HTTP(S) URL as a CD-ROM
  media mount-file <name>     mount an ISO from the device's image storage as a CD-ROM
  media unmount               detach the virtual media
  media delete <name>         delete a file from the device's image storage
  keys <token>...             send keys in one session: Delete F11 Up Enter Ctrl+Alt+Delete
                              Downx3 0x63 wait:1500
  rpc <method> [json-params]  call any JSON-RPC method and print the result

TLS_PIN=auto pins the key of a JetKVM reached over https:// at first contact.
Host comes from -host, JETKVM_HOST or BMC_ENDPOINT. Password comes from
JETKVM_PASSWORD or BMC_PASSWORD. Every command except status and watts takes
over the JetKVM's single session and signs out a browser that is logged in.
`

func env(names ...string) string {
	for _, n := range names {
		if v := os.Getenv(n); v != "" {
			return v
		}
	}
	return ""
}

func envMs(name string, def int) time.Duration {
	if n, err := strconv.Atoi(os.Getenv(name)); err == nil && n >= 0 {
		return time.Duration(n) * time.Millisecond
	}
	return time.Duration(def) * time.Millisecond
}

// powerAttempts is how many times "power on|off" sends the request before giving up.
func powerAttempts() int {
	if n, err := strconv.Atoi(os.Getenv("JETKVM_POWER_ATTEMPTS")); err == nil && n > 0 {
		return n
	}
	return 3
}

func main() {
	host := flag.String("host", env("JETKVM_HOST", "BMC_ENDPOINT"), "JetKVM address")
	timeout := flag.Duration("timeout", 50*time.Second, "overall time limit")
	cycleOff := flag.Duration("off-time", 5*time.Second, "how long 'power cycle' keeps the output off")
	verify := flag.Bool("verify-tls", false, "verify the device certificate when the host is https://")
	flag.Usage = func() { fmt.Fprint(os.Stderr, usage); flag.PrintDefaults() }
	flag.Parse()
	args := flag.Args()
	if len(args) == 0 {
		flag.Usage()
		os.Exit(2)
	}
	c, err := jetkvm.New(*host, env("JETKVM_PASSWORD", "BMC_PASSWORD"), *verify)
	if err != nil {
		fail(err)
	}
	// TLS_PIN=auto: trust on first use for a JetKVM reached over https:// (the key it presents
	// is recorded in FAKEFISH_LOCK_DIR and required from then on). -verify-tls wins over it.
	if !*verify && strings.EqualFold(os.Getenv("TLS_PIN"), "auto") {
		dir := os.Getenv("FAKEFISH_LOCK_DIR")
		if dir == "" {
			dir = os.TempDir()
		}
		c.PinTLS(dir)
	}
	// "power on|off" may send the request several times, each followed by a wait for the output
	// to change. The default limit would cut the last attempt short, so make room for all of
	// them (plus the time a session takes to set up) unless -timeout was given.
	explicit := false
	flag.Visit(func(f *flag.Flag) { explicit = explicit || f.Name == "timeout" })
	if !explicit && len(args) > 1 && args[0] == "power" {
		need := time.Duration(powerAttempts()) * (envMs("JETKVM_POWER_WAIT_MS", 15000) + 15*time.Second)
		if args[1] == "cycle" { // an off, the pause, then an on
			need = 2*need + *cycleOff
		}
		if (args[1] == "on" || args[1] == "off" || args[1] == "cycle") && need > *timeout {
			*timeout = need
		}
	}
	ctx, cancel := context.WithTimeout(context.Background(), *timeout)
	defer cancel()
	if err := run(ctx, c, args, *cycleOff); err != nil {
		fail(err)
	}
}

func fail(err error) {
	fmt.Fprintln(os.Stderr, "jetkvmctl:", err)
	if errors.Is(err, jetkvm.ErrAuth) {
		os.Exit(3)
	}
	os.Exit(1)
}

func need(args []string, n int) error {
	if len(args) < n {
		return errors.New("missing argument; run jetkvmctl -h")
	}
	return nil
}

func run(ctx context.Context, c *jetkvm.Client, args []string, cycleOff time.Duration) error {
	switch args[0] {
	case "status":
		on, err := c.DCOn(ctx)
		if err != nil {
			return err
		}
		if on {
			fmt.Println("On")
		} else {
			fmt.Println("Off")
		}
		return nil
	case "watts":
		m, err := c.Metrics(ctx)
		if err != nil {
			return err
		}
		w, ok := m["jetkvm_dc_power_watts"]
		if !ok {
			return jetkvm.ErrNoDC
		}
		fmt.Printf("%.1f\n", w)
		return nil
	case "power":
		if err := need(args, 2); err != nil {
			return err
		}
		return power(ctx, c, args[1], cycleOff)
	case "media":
		if err := need(args, 2); err != nil {
			return err
		}
		return media(ctx, c, args[1:])
	case "keys":
		steps, err := jetkvm.ParseSequence(args[1:])
		if err != nil {
			return err
		}
		if len(steps) == 0 {
			return errors.New("no keys given")
		}
		hold, gap := envMs("JETKVM_KEY_HOLD_MS", 50), envMs("JETKVM_KEY_GAP_MS", 100)
		return c.Session(ctx, func(call jetkvm.RPC) error { return jetkvm.SendKeys(call, steps, hold, gap) })
	case "rpc":
		if err := need(args, 2); err != nil {
			return err
		}
		params := map[string]any{}
		if len(args) > 2 {
			if err := json.Unmarshal([]byte(args[2]), &params); err != nil {
				return fmt.Errorf("params must be a JSON object: %w", err)
			}
		}
		return call1(ctx, c, args[1], params, true)
	}
	return fmt.Errorf("unknown command %q; run jetkvmctl -h", args[0])
}

func call1(ctx context.Context, c *jetkvm.Client, method string, params map[string]any, print bool) error {
	return c.Session(ctx, func(call jetkvm.RPC) error {
		res, err := call(method, params)
		if err == nil && print {
			if len(res) == 0 {
				res = []byte("null")
			}
			fmt.Println(string(res))
		}
		return err
	})
}

func power(ctx context.Context, c *jetkvm.Client, action string, cycleOff time.Duration) error {
	switch action {
	case "on":
		return switchDC(ctx, c, true)
	case "off":
		return switchDC(ctx, c, false)
	case "cycle":
		// Off and on are each confirmed against /metrics and resent if the module ignored them.
		// Without the check, an ignored "off" would look like a successful restart of a machine
		// that never lost power.
		if err := switchDC(ctx, c, false); err != nil {
			return fmt.Errorf("power cycle: the output did not go off, nothing was restarted: %w", err)
		}
		select {
		case <-time.After(cycleOff):
		case <-ctx.Done():
			return fmt.Errorf("power cycle: DC output was switched OFF and time ran out before it was switched back on: %w", ctx.Err())
		}
		if err := switchDC(ctx, c, true); err != nil {
			return fmt.Errorf("power cycle: DC output was switched OFF but could not be switched back on: %w", err)
		}
		return nil
	}
	return fmt.Errorf("power: want on, off or cycle, got %q", action)
}

// switchDC sets the DC output and returns once /metrics reports the new state.
func switchDC(ctx context.Context, c *jetkvm.Client, want bool) error {
	word := map[bool]string{true: "on", false: "off"}[want]
	// Already there: do not take over the session for nothing.
	if on, err := c.DCOn(ctx); err == nil && on == want {
		return nil
	}
	// The DC module sometimes ignores a switch request, mostly right after the machine has
	// booted: the RPC succeeds and the output never changes. Send it again instead of failing.
	// A rejected password is never sent twice, and nothing is retried once time has run out.
	attempts, powerWait := powerAttempts(), envMs("JETKVM_POWER_WAIT_MS", 15000)
	var err error
	for i := 1; i <= attempts; i++ {
		err = c.Session(ctx, func(call jetkvm.RPC) error {
			_, err := call("setDCPowerState", map[string]any{"enabled": want})
			return err
		})
		if err == nil {
			if err = c.WaitDC(ctx, want, powerWait); err == nil {
				return nil
			}
		}
		if errors.Is(err, jetkvm.ErrAuth) || ctx.Err() != nil {
			return err
		}
		if i < attempts {
			fmt.Fprintf(os.Stderr, "jetkvmctl: power %s, attempt %d of %d: %v; sending it again\n", word, i, attempts, err)
		}
	}
	return err
}

// mediaMode is CDROM or Disk. The old scripts passed "ro", which the device
// does not know and treated as Disk; set JETKVM_MEDIA_MODE=Disk to get that back.
func mediaMode() string {
	if m := os.Getenv("JETKVM_MEDIA_MODE"); m != "" {
		return m
	}
	return "CDROM"
}

func media(ctx context.Context, c *jetkvm.Client, args []string) error {
	switch args[0] {
	case "state":
		return call1(ctx, c, "getVirtualMediaState", nil, true)
	case "list":
		return call1(ctx, c, "listStorageFiles", nil, true)
	case "unmount":
		return call1(ctx, c, "unmountImage", nil, false)
	case "mount-url", "mount-file", "delete":
		if err := need(args, 2); err != nil {
			return err
		}
	default:
		return fmt.Errorf("media: unknown subcommand %q", args[0])
	}
	switch args[0] {
	case "mount-url":
		if !strings.HasPrefix(args[1], "http://") && !strings.HasPrefix(args[1], "https://") {
			return errors.New("media mount-url: the URL must start with http:// or https://")
		}
		return call1(ctx, c, "mountWithHTTP", map[string]any{"url": args[1], "mode": mediaMode()}, false)
	case "mount-file":
		return call1(ctx, c, "mountWithStorage", map[string]any{"filename": args[1], "mode": mediaMode()}, false)
	}
	return call1(ctx, c, "deleteStorageFile", map[string]any{"filename": args[1]}, false)
}
