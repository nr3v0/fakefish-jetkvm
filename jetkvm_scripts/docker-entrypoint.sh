#!/bin/sh
# Installs the SSH key used by MEDIA_MODE=storage, if one was provided, then starts FakeFish.
# The key is optional: without it only MEDIA_MODE=http can mount media.
set -e
key=/opt/fakefish/.ssh/id_rsa_jetkvm
umask 177
if [ -n "${FAKEFISH_SSH_KEY:-}" ]; then
  printf '%s\n' "$FAKEFISH_SSH_KEY" > "$key"
elif [ -f /run/secrets/fakefish_ssh_key ]; then
  cat /run/secrets/fakefish_ssh_key > "$key"
else
  echo "No JetKVM SSH key provided: MEDIA_MODE=storage cannot download ISOs" >&2
fi
umask 022
if [ $# -eq 0 ] || [ "${1#-}" != "$1" ]; then
  set -- /usr/bin/python3 -u /opt/fakefish/fakefish.py "$@"
fi
exec "$@"
