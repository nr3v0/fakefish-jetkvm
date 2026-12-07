#!/bin/bash
# Hard restart (ForceRestart / GracefulRestart / PowerCycle) whether the machine is on or off:
# cut power, wait RESTART_OFF_SECONDS, power on.
. "$(dirname "$0")/common.sh"
machine_cycle || exit $?
wait_for_state On 30 || exit 1
bootonce_after_poweron
