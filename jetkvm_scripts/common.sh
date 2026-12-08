#!/bin/bash
# Shared helper for the FakeFish JetKVM provider.
# FakeFish exports BMC_ENDPOINT (--remote-bmc: the JetKVM address) and BMC_USERNAME / BMC_PASSWORD
# (the caller's Basic Auth). The JetKVM has no user names, so only the password is used, and the
# device is what checks it. It reaches jetkvmctl through the environment, never the command line.
set -o pipefail
: "${BMC_ENDPOINT:?BMC_ENDPOINT not set}"
FF_SSH_KEY="${FF_SSH_KEY:-${JETKVM_SSH_KEY:-}}"   # JETKVM_SSH_KEY: the older name, still read
. "${FAKEFISH_LIB:-/opt/fakefish/lib/fakefish-lib.sh}"

export JETKVM_HOST="$BMC_ENDPOINT" JETKVM_PASSWORD="${BMC_PASSWORD:-}"
JETKVMCTL="${JETKVMCTL:-/opt/fakefish/bin/jetkvmctl}"
jetkvm() { "$JETKVMCTL" "$@"; }
# Asked by the shared library before it switches a PDU outlet with the instance's own key:
# does the JetKVM accept the caller's password? (Like every session, it signs a browser out.)
caller_check() { jetkvm media state >/dev/null; }

# POWER_BACKEND: dc   the JetKVM DC power module (default; a hard cut, there is no graceful path)
#                pdu  a UniFi PDU outlet (unifi-pdu in the core; variables in the README)
#                none no power control; PowerState comes from STATUS_PROBE
POWER_BACKEND="${POWER_BACKEND:-dc}"

power_status() {
  case "$POWER_BACKEND" in
    dc)   jetkvm status ;;
    pdu)  pdu status ;;
    none) probe_status ;;
    *) log_error "unsupported POWER_BACKEND '$POWER_BACKEND' (dc, pdu or none)"; return 1 ;;
  esac
}
machine_on() {
  case "$POWER_BACKEND" in
    dc)   jetkvm power on ;;      # returns once /metrics reports the output on
    pdu)  pdu on ;;
    none) no_power_control "power on" ;;
  esac
}
machine_off() {
  case "$POWER_BACKEND" in
    dc)   jetkvm power off ;;
    pdu)  pdu off ;;
    none) no_power_control "power off" ;;
  esac
}
machine_cycle() {
  case "$POWER_BACKEND" in
    dc)   jetkvm -off-time "${RESTART_OFF_SECONDS:-5}s" power cycle ;;
    pdu)  PDU_CYCLE_SECONDS="${RESTART_OFF_SECONDS:-10}" pdu cycle ;;
    none) no_power_control "restart" ;;
  esac
}

# Used by the shared boot macro: the whole sequence goes out in one JetKVM session, so the
# timing between keys is not disturbed by logins.
hid_sequence() { jetkvm -timeout "${BOOT_MACRO_TIMEOUT:-120}s" keys "$@"; }

# Root SSH to the JetKVM (developer mode and an authorised key on the device) is ff_ssh from the
# shared library. Used for MEDIA_MODE=storage and for screen checks; everything else goes
# through jetkvmctl.

# Screen check for the boot macro (BOOT_MACRO_MENU_CHECK=bright:<n> and friends): one raw frame
# from the JetKVM's capture device, reduced to its mean brightness (0 to 255). The frame is
# YUYV, so every second byte is a brightness value. The JetKVM has no OCR: text: checks are
# not available here. Fails when there is no video signal (machine off).
screen_brightness() {
  # The grab never returns when there is no signal, so it is killed after a few seconds.
  FF_SSH_TIME_LIMIT="${SCREEN_GRAB_TIMEOUT:-20}" ff_ssh '
    f=/tmp/ff-frame.raw; rm -f $f
    v4l2-ctl -d /dev/video0 --stream-mmap=3 --stream-skip=2 --stream-count=1 --stream-to=$f >/dev/null 2>&1 &
    p=$!; ( sleep 8; kill -9 $p 2>/dev/null ) & w=$!
    wait $p; kill $w 2>/dev/null
    cat $f 2>/dev/null; rm -f $f' |
    python3 -c 'import sys
y = sys.stdin.buffer.read()[0::2]
if len(y) < 1000: sys.exit(1)
print(sum(y) // len(y))' || { log_error "could not read a frame from the JetKVM (no video signal?)"; return 1; }
}
