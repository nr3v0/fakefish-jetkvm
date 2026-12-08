#!/bin/bash
# Exercises every script with tests/fake-jetkvmctl in place of the real client.
# No JetKVM and no container needed:  tests/run.sh
set -u
here=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d); trap 'rm -r "$work"' EXIT
export FAKEFISH_LIB="${FAKEFISH_LIB:-$here/../fakefish-ipmi/lib/fakefish-lib.sh}" FAKEFISH_STATE_DIR="$work/state"
export JETKVMCTL="$here/tests/fake-jetkvmctl" FAKE_DIR="$work" BMC_ENDPOINT=192.0.2.1 BMC_USERNAME=x BMC_PASSWORD=pw
echo Off > "$work/power"; : > "$work/mounted"; : > "$work/calls.log"
echo '{"files":[{"filename":"agent.iso","size":4096}]}' > "$work/files"
s="$here/jetkvm_scripts"; fails=0
check() { # description, expected exit code, command...
  local what=$1 want=$2; shift 2
  "$@" >"$work/out" 2>"$work/err"; local rc=$?
  if [ "$rc" = "$want" ]; then echo "ok    $what"; else echo "FAIL  $what (exit $rc, wanted $want)"; sed 's/^/        /' "$work/err"; fails=$((fails + 1)); fi
}
expect() { eval "$1" || { echo "FAIL  expected: $1"; fails=$((fails + 1)); }; }
fast="BOOT_MACRO_START_DELAY_MS=0 BOOT_MACRO_ENTER_INTERVAL_MS=0 BOOT_MACRO_MENU_DELAY_MS=0"

check "status prints the DC state"             0 "$s/status.sh";            expect '[ "$(cat $work/out)" = Off ]'
check "power on"                               0 "$s/poweron.sh";           expect 'grep -qx "power on" $work/calls.log'
: > "$work/calls.log"
check "power on when already on does nothing"  0 "$s/poweron.sh";           expect '! grep -q "^power" $work/calls.log'
check "restart is one DC cycle"                0 "$s/restart.sh";           expect 'grep -q "power cycle" $work/calls.log'
check "power off"                              0 "$s/poweroff.sh";          expect '[ "$(cat $work/power)" = Off ]'
check "graceful shutdown is refused"           1 "$s/gracefulshutdown.sh"
check "boot once, passive: no power change"    0 "$s/bootfromcdonce.sh";    expect '[ "$(cat $work/power)" = Off ]'
check "boot once, macro: arms, no keys yet"    0 env BOOT_ONCE_STRATEGY=macro "$s/bootfromcdonce.sh"
expect '[ -f $work/state/bootonce-armed ] && ! grep -q keys $work/calls.log'
check "armed macro plays after power on"       0 env $fast "$s/poweron.sh"
expect 'grep -q "keys wait:0 KpDelete .* Left wait:300 Up wait:300 Up .* Enter wait:500 Enter" $work/calls.log'
expect '[ ! -f $work/state/bootonce-armed ]'
: > "$work/calls.log"
check "a later restart plays no macro"         0 "$s/restart.sh";           expect '! grep -q keys $work/calls.log'
check "macro variables override the profile"   0 bash -c ". '$s/common.sh'; BOOT_MACRO_ENTER_KEY=F11 BOOT_MACRO_ENTER_COUNT=1 BOOT_MACRO_NAV_KEYS= run_boot_macro"
expect 'grep -q "keys wait:2000 F11 wait:1500 wait:5000 wait:1000 Enter" $work/calls.log'
check "mount a file already on the device"     0 "$s/mountcd.sh" "http://192.0.2.9/isos/agent.iso?x=1"
expect '[ "$(cat $work/mounted)" = agent.iso ] && ! grep -q delete $work/calls.log'
: > "$work/calls.log"
check "mounting it again changes nothing"      0 "$s/mountcd.sh" "http://192.0.2.9/isos/agent.iso"
expect '! grep -q "mount-file\|unmount" $work/calls.log'
check "mount never switches power"             0 true;                      expect '! grep -q "^power" $work/calls.log'
check "a missing ISO needs the SSH key"        1 "$s/mountcd.sh" "http://192.0.2.9/isos/other.iso"
# stale-ISO detection: a fake curl reports a fixed size and an ETag, a fake ssh "downloads"
mkdir -p "$work/bin"; : > "$work/key"
cat > "$work/bin/curl" <<'EOF'
#!/bin/bash
printf 'HTTP/1.1 200 OK\r\nContent-Length: 4096\r\nETag: "%s"\r\n' "$(cat "$FAKE_DIR/etag")"
EOF
cat > "$work/bin/ssh" <<'EOF'
#!/bin/bash
echo ssh >> "$FAKE_DIR/calls.log"
echo '{"files":[{"filename":"agent.iso","size":4096}]}' > "$FAKE_DIR/files"
EOF
chmod +x "$work/bin/curl" "$work/bin/ssh"
tagged="env PATH=$work/bin:$PATH JETKVM_SSH_KEY=$work/key"
echo v1 > "$work/etag"; : > "$work/calls.log"
check "same name and size, no record: download"  0 $tagged "$s/mountcd.sh" "http://192.0.2.9/isos/agent.iso"
expect 'grep -q "media delete agent.iso" $work/calls.log && grep -qx ssh $work/calls.log'
: > "$work/calls.log"
check "same ETag as recorded: reuse the file"    0 $tagged "$s/mountcd.sh" "http://192.0.2.9/isos/agent.iso"
expect '! grep -q "delete\|ssh" $work/calls.log'
echo v2 > "$work/etag"
check "rebuilt ISO, same size, new ETag: download" 0 $tagged "$s/mountcd.sh" "http://192.0.2.9/isos/agent.iso"
expect 'grep -q "media delete agent.iso" $work/calls.log && grep -qx ssh $work/calls.log && [ "$(cat $work/mounted)" = agent.iso ]'
: > "$work/calls.log"
check "MEDIA_ALWAYS_DOWNLOAD=1 downloads anyway"  0 $tagged MEDIA_ALWAYS_DOWNLOAD=1 "$s/mountcd.sh" "http://192.0.2.9/isos/agent.iso"
expect 'grep -qx ssh $work/calls.log'
# screen checks: a fake ssh answers the frame grab with a frame of the brightness in $FAKE_DIR/luma
cat > "$work/bin/ssh" <<'EOF2'
#!/bin/bash
echo ssh >> "$FAKE_DIR/calls.log"
case "$*" in *v4l2-ctl*) python3 -c "import sys; sys.stdout.buffer.write(bytes([int(open('$FAKE_DIR/luma').read()), 128]) * 4000)" ;; esac
EOF2
echo 20 > "$work/luma"; echo On > "$work/power"; : > "$work/calls.log"
chk="$tagged $fast BOOT_ONCE_STRATEGY=macro SCREEN_CHECK_INTERVAL_MS=50"
check "screen brightness is read from a frame"  0 $tagged bash -c ". '$s/common.sh'; screen_brightness"
expect '[ "$(cat $work/out)" = 20 ]'
check "menu check fails on a dark screen"       1 $chk BOOT_MACRO_MENU_CHECK=bright:60 BOOT_MACRO_MENU_TIMEOUT_MS=200 bash -c ". '$s/common.sh'; run_boot_macro"
expect 'grep -q "keys wait:0 KpDelete" $work/calls.log && ! grep -q "Left" $work/calls.log'
echo 120 > "$work/luma"; : > "$work/calls.log"
check "menu check passes on a bright screen"    0 $chk BOOT_MACRO_MENU_CHECK=bright:60 bash -c ". '$s/common.sh'; run_boot_macro"
expect '[ "$(grep -c "^keys\|keys " $work/calls.log)" = 2 ] && grep -q "Left wait:300 Up" $work/calls.log'
check "result check fails when the screen stays bright" 1 $chk BOOT_MACRO_RESULT_CHECK=dark:40 BOOT_MACRO_RESULT_TIMEOUT_MS=200 bash -c ". '$s/common.sh'; run_boot_macro"
check "a text check is refused: no OCR here"    1 $chk BOOT_MACRO_MENU_CHECK=text:Setup bash -c ". '$s/common.sh'; run_boot_macro"
check "http mode mounts the URL"               0 env MEDIA_MODE=http "$s/mountcd.sh" "http://192.0.2.9/isos/other.iso"
expect 'grep -q "media mount-url http://192.0.2.9/isos/other.iso" $work/calls.log'
: > "$work/calls.log"
check "http mode: the same URL again changes nothing" 0 env MEDIA_MODE=http "$s/mountcd.sh" "http://192.0.2.9/isos/other.iso"
expect '! grep -q "mount-url\|unmount" $work/calls.log'
check "http mode: another URL unmounts first"  0 env MEDIA_MODE=http "$s/mountcd.sh" "http://192.0.2.9/isos/third.iso"
expect 'grep -q "media unmount" $work/calls.log && [ "$(cat $work/mounted)" = http://192.0.2.9/isos/third.iso ]'
check "http mode: back to the first URL"       0 env MEDIA_MODE=http "$s/mountcd.sh" "http://192.0.2.9/isos/other.iso"
check "mount rejects a URL with a quote"       1 "$s/mountcd.sh" "http://192.0.2.9/a'b.iso"
check "mount rejects a non-http URL"           1 "$s/mountcd.sh" "ftp://192.0.2.9/a.iso"
check "media status prints the mounted URL"    0 "$s/mediastatus.sh";       expect '[ "$(cat $work/out)" = http://192.0.2.9/isos/other.iso ]'
check "unmount"                                0 "$s/unmountcd.sh";         expect '[ ! -s $work/mounted ]'
check "unmount with nothing mounted"           0 "$s/unmountcd.sh"
check "no power control: power off is refused" 1 env POWER_BACKEND=none STATUS_PROBE=fixed:On "$s/poweroff.sh"
expect '! grep -q "$BMC_PASSWORD" $work/calls.log'
check "media status prints nothing when empty" 0 "$s/mediastatus.sh";       expect '[ ! -s $work/out ]'
echo Off > "$work/power"
check "a rejected password exits 3: power on"  3 env FAKE_BAD_PASSWORD=1 "$s/poweron.sh"
check "a rejected password exits 3: mount"     3 env FAKE_BAD_PASSWORD=1 MEDIA_MODE=http "$s/mountcd.sh" "http://192.0.2.9/isos/other.iso"
check "a rejected password exits 3: media status" 3 env FAKE_BAD_PASSWORD=1 "$s/mediastatus.sh"
# a boot macro that fails must not turn a power-on that worked into a failed Reset
echo Off > "$work/power"
check "boot once, macro: arm again"            0 env BOOT_ONCE_STRATEGY=macro "$s/bootfromcdonce.sh"
check "a failed macro leaves power on a success" 0 env $fast BOOT_MACRO_MENU_CHECK=text:Setup "$s/poweron.sh"
expect '[ "$(cat $work/power)" = On ] && grep -q "boot macro failed" $work/err'
# PDU backend: the outlet is switched with the instance's key, so the JetKVM has to accept the
# caller's password first. A fake unifi-pdu records what it was asked to do.
cat > "$work/bin/unifi-pdu" <<'EOF3'
#!/bin/bash
echo "pdu $*" >> "$FAKE_DIR/calls.log"; [ "$1" = status ] && cat "$FAKE_DIR/outlet"; exit 0
EOF3
chmod +x "$work/bin/unifi-pdu"; echo Off > "$work/outlet"; : > "$work/calls.log"
pdu="env POWER_BACKEND=pdu UNIFI_PDU_BIN=$work/bin/unifi-pdu FAKEFISH_LOCK_DIR=$work/locks"; mkdir -p "$work/locks"
check "pdu: reading the outlet needs no login"   0 $pdu FAKE_BAD_PASSWORD=1 "$s/status.sh"
check "pdu: a rejected password switches nothing" 3 $pdu FAKE_BAD_PASSWORD=1 "$s/poweroff.sh"
expect '! grep -q "pdu off\|pdu on\|pdu cycle" $work/calls.log'
check "pdu: restart with a rejected password"    3 $pdu FAKE_BAD_PASSWORD=1 "$s/restart.sh"
expect '! grep -q "pdu cycle" $work/calls.log'
check "pdu: device down, caller never seen: refused" 1 $pdu JETKVMCTL=/bin/false "$s/poweroff.sh"
expect '! grep -q "pdu off" $work/calls.log'
check "pdu: an accepted password switches"       0 $pdu "$s/poweroff.sh"
expect 'grep -q "pdu off" $work/calls.log && ls $work/locks/caller-*.ok >/dev/null'
: > "$work/calls.log"
check "pdu: device down, same caller as last time: allowed" 0 $pdu JETKVMCTL=/bin/false "$s/poweroff.sh"
expect 'grep -q "pdu off" $work/calls.log'
: > "$work/calls.log"
check "pdu: device down, another password: refused" 1 $pdu JETKVMCTL=/bin/false BMC_PASSWORD=guess "$s/poweroff.sh"
expect '! grep -q "pdu off" $work/calls.log'
check "pdu: PDU_ALLOW_UNVERIFIED lets it through" 0 $pdu JETKVMCTL=/bin/false BMC_PASSWORD=guess PDU_ALLOW_UNVERIFIED=true "$s/poweroff.sh"
expect 'grep -q "pdu off" $work/calls.log'
echo; [ "$fails" = 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
