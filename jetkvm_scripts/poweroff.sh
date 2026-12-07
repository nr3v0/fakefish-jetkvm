#!/bin/bash
# Hard power off (ForceOff) and return once the machine reports Off. This is the fencing path.
. "$(dirname "$0")/common.sh"
machine_off || exit $?
wait_for_state Off 30
