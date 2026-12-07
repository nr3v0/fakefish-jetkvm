#!/bin/bash
# Power on and return once the machine reports On. No-op if it is already on.
. "$(dirname "$0")/common.sh"
if [ "$(power_status)" = On ]; then
  log_info "$BMC_ENDPOINT is already on"
  exit 0
fi
machine_on || exit $?
wait_for_state On 30 || exit 1
# If a Boot PATCH armed the boot macro, this is the power-on it was waiting for.
bootonce_after_poweron
