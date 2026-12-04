#!/bin/bash
# Shared helper for the FakeFish JetKVM provider.
# FakeFish exports BMC_ENDPOINT (--remote-bmc: the JetKVM address) and BMC_USERNAME / BMC_PASSWORD
# (the caller's Basic Auth). The JetKVM has no user names, so only the password is used, and the
# device is what checks it. It reaches jetkvmctl through the environment, never the command line.
set -o pipefail
: "${BMC_ENDPOINT:?BMC_ENDPOINT not set}"
. "${FAKEFISH_LIB:-/opt/fakefish/lib/fakefish-lib.sh}"

export JETKVM_HOST="$BMC_ENDPOINT" JETKVM_PASSWORD="${BMC_PASSWORD:-}"
JETKVMCTL="${JETKVMCTL:-/opt/fakefish/bin/jetkvmctl}"
jetkvm() { "$JETKVMCTL" "$@"; }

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
