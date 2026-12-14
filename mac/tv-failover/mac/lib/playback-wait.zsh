# Playback wait helpers (zsh or bash). Pure math is unit-tested; the drill
# loops with a live countdown and refuses Enter until the deadline.

# playback_required_secs → default 300; override with TVFO_PLAYBACK_SECS (tests).
playback_required_secs() {
  local s="${TVFO_PLAYBACK_SECS:-300}"
  if [[ ! "${s}" =~ ^[0-9]+$ ]] || [[ "${s}" -lt 1 ]]; then
    s=300
  fi
  printf '%s\n' "${s}"
}

# playback_remaining <start_epoch> <now_epoch> <required_secs>
# Prints seconds left (0 if ready). Exit 0 always.
playback_remaining() {
  local start="${1:-0}" now="${2:-0}" need="${3:-300}" left
  left=$(( need - (now - start) ))
  if [[ "${left}" -lt 0 ]]; then
    left=0
  fi
  printf '%s\n' "${left}"
}

# playback_ready <start_epoch> <now_epoch> <required_secs> → exit 0 if elapsed >= need
playback_ready() {
  local left
  left="$(playback_remaining "$1" "$2" "$3")"
  [[ "${left}" -eq 0 ]]
}

# Format MM:SS for countdown display.
playback_fmt() {
  local s="${1:-0}" m
  m=$(( s / 60 ))
  s=$(( s % 60 ))
  printf '%d:%02d' "${m}" "${s}"
}
