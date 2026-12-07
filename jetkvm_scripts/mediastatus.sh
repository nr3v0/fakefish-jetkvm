#!/bin/bash
# Prints what the JetKVM has mounted as virtual media (the URL or the file name), or nothing.
# FakeFish runs this for GET VirtualMedia/Cd, so the answer survives a container restart.
# Reading it opens a session, which signs a browser out of the JetKVM: set
# FAKEFISH_MEDIA_STATE=memory on the instance if something polls that resource often.
. "$(dirname "$0")/common.sh"
state=$(jetkvm media state) || exit $?
[ -n "$state" ] && [ "$state" != null ] || exit 0
jq -r '(.url // "") as $u | (.filename // "") as $f | if $u != "" then $u elif $f != "" then $f else "mounted" end' <<<"$state"
