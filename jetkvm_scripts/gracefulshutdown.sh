#!/bin/bash
# GracefulShutdown is not possible here: the DC module and a PDU outlet can only cut power,
# and the JetKVM has no connection to the machine's power button. Fail clearly instead of
# cutting power under a caller that asked for a clean shutdown.
. "$(dirname "$0")/common.sh"
log_error "GracefulShutdown is not supported with POWER_BACKEND=$POWER_BACKEND; shut the OS down itself, or use ForceOff"
exit 1
