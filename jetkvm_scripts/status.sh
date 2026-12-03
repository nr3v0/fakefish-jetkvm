#!/bin/bash
# Prints On or Off for the real machine. Non-zero exit if it cannot be read.
# With the DC module this is a plain GET of the JetKVM's /metrics page: no login session,
# so polling does not sign anybody out of the JetKVM console.
. "$(dirname "$0")/common.sh"
power_status
