#!/bin/bash
# Make the ISO at $1 the JetKVM's virtual CD and return once it is attached.
# Does not change the machine's power state.
#
# MEDIA_MODE=storage (default): the JetKVM downloads the ISO into its own image storage over
#   SSH (needs developer mode and an authorised key on the JetKVM), then mounts the file.
# MEDIA_MODE=http: the JetKVM mounts the URL directly and reads it while the machine uses the
#   CD. No SSH key needed; the server must stay reachable from the JetKVM.
. "$(dirname "$0")/common.sh"

url="${1:?usage: mountcd.sh <iso-url>}"
case "$url" in
  http://*|https://*) ;;
  *) log_error "image URL must be http:// or https://"; exit 1 ;;
esac
case "$url" in *"'"*|*" "*) log_error "image URL contains a quote or a space"; exit 1 ;; esac

# One media change at a time per JetKVM; a second request waits instead of failing.
ff_lock "media-$BMC_ENDPOINT" || exit 1

if [ "${MEDIA_MODE:-storage}" = http ]; then
  # Mounting the URL that is already mounted must change nothing: a remount takes the CD away
  # from a machine that may be running from it.
  state=$(jetkvm media state) || exit $?
  if [ "$(jq -r '.url // empty' <<<"$state")" = "$url" ]; then
    log_info "$url is already mounted"
    exit 0
  fi
  [ -n "$state" ] && [ "$state" != null ] && jetkvm media unmount 2>/dev/null
  jetkvm media mount-url "$url" || exit $?
  log_info "mounted $url over HTTP"
  exit 0
fi

# File name on the device: the last path element, without the query string.
name="${url%%\?*}"; name="${name%%#*}"; name="$(basename "$name" | tr -c 'A-Za-z0-9._\n-' '_')"
[ -n "$name" ] || { log_error "cannot work out a file name from $url"; exit 1; }

# A rebuilt ISO usually keeps its name and often its exact size, so name and size are not enough.
# The server's ETag (or Last-Modified) is recorded when the file is downloaded; the copy on the
# JetKVM is reused only while the server still reports the same one. With no record (first use,
# container restarted) the file is downloaded again. A server that sends neither header gets the
# old name-and-size comparison. MEDIA_ALWAYS_DOWNLOAD=1 downloads every time.
head=$(curl -sILk --max-time 20 "$url" | tr -d '\r')
want_size=$(echo "$head" | awk 'tolower($1)=="content-length:"{v=$2} END{print v}')
want_tag=$(echo "$head" | awk 'tolower($1)=="etag:"{e=$0} tolower($1)=="last-modified:"{m=$0} END{print (e != "" ? e : m)}')
stamp="$FAKEFISH_STATE_DIR/media-$(echo "$BMC_ENDPOINT" | tr -c 'A-Za-z0-9._\n-' '_')-$name.tag"
have_size=$(jetkvm media list | jq -r --arg n "$name" '.files[]? | select(.filename == $n) | .size') || exit $?
mounted=$(jetkvm media state | jq -r '.filename // empty') || exit $?

same=no
if [ -n "$have_size" ] && { [ -z "$want_size" ] || [ "$want_size" = "$have_size" ]; }; then
  if [ -z "$want_tag" ] || [ "$(cat "$stamp" 2>/dev/null)" = "$want_tag" ]; then same=yes; fi
fi
[ "${MEDIA_ALWAYS_DOWNLOAD:-0}" = 1 ] && same=no

if [ "$same" = yes ]; then
  if [ "$mounted" = "$name" ]; then
    log_info "$name is already mounted"
    exit 0
  fi
  log_info "$name is already on the JetKVM ($have_size bytes)"
else
  [ -r "$JETKVM_SSH_KEY" ] || { log_error "no SSH key at $JETKVM_SSH_KEY: provide the fakefish_ssh_key secret, or set MEDIA_MODE=http"; exit 1; }
  jetkvm media unmount 2>/dev/null; mounted=""
  [ -n "$have_size" ] && jetkvm media delete "$name" 2>/dev/null
  rm -f "$stamp"
  log_info "downloading $url to the JetKVM as $name"
  dir=/userdata/jetkvm/images
  jetkvm_ssh "wget -q -O '$dir/$name.part' '$url' && mv '$dir/$name.part' '$dir/$name'" \
    || { log_error "download onto the JetKVM failed"; exit 1; }
  [ -n "$want_tag" ] && printf '%s\n' "$want_tag" > "$stamp"
fi

[ -n "$mounted" ] && jetkvm media unmount 2>/dev/null
jetkvm media mount-file "$name" || exit $?
log_info "mounted $name"
