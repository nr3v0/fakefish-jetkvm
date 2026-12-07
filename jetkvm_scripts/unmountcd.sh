#!/bin/bash
# Detach the virtual CD. Succeeds if nothing is attached.
. "$(dirname "$0")/common.sh"
ff_lock "media-$BMC_ENDPOINT" 120 || exit 1
mounted=$(jetkvm media state) || exit $?
if [ -z "$mounted" ] || [ "$mounted" = null ]; then
  log_info "nothing is mounted"
  exit 0
fi
jetkvm media unmount
