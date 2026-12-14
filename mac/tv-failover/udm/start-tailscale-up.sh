#!/usr/bin/env bash
# Start `tailscale up` and leave it running for login.
# Kill only a process whose argv *starts* with "tailscale up" — never the
# wrapper shell (its command line only *contains* that string).
set -u
LOG="${TVFO_TS_UP_LOG:-/tmp/tvfo-tailscale-up.log}"
pkill -f '^tailscale up' 2>/dev/null || true
: > "${LOG}"
nohup tailscale up "$@" >> "${LOG}" 2>&1 </dev/null &
echo started
