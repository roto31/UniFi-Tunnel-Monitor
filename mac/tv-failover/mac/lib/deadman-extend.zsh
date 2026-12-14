# Dead-man slack helpers (zsh or bash). Pure; unit-tested.
# If less than 12 min remain, re-arm for +15 min (cap 30).

DEADMAN_EXTEND_THRESH_SECS="${DEADMAN_EXTEND_THRESH_SECS:-720}"
DEADMAN_EXTEND_ADD_MIN="${DEADMAN_EXTEND_ADD_MIN:-15}"
DEADMAN_EXTEND_CAP_MIN="${DEADMAN_EXTEND_CAP_MIN:-30}"

# deadman_secs_left <expires_epoch> [now_epoch] → seconds remaining (≥ 0)
deadman_secs_left() {
  local expires="${1:-0}" now="${2:-}"
  if [[ -z "${now}" ]]; then
    now="$(date +%s)"
  fi
  local left=$(( expires - now ))
  if [[ "${left}" -lt 0 ]]; then
    left=0
  fi
  printf '%s\n' "${left}"
}

# deadman_need_extend <secs_left> [threshold_secs] → exit 0 if should re-arm
deadman_need_extend() {
  local left="${1:-0}" thresh="${2:-${DEADMAN_EXTEND_THRESH_SECS}}"
  [[ "${left}" -lt "${thresh}" ]]
}

# deadman_extend_minutes [add] [cap] → minutes to re-arm (add capped)
deadman_extend_minutes() {
  local add="${1:-${DEADMAN_EXTEND_ADD_MIN}}" cap="${2:-${DEADMAN_EXTEND_CAP_MIN}}"
  if [[ ! "${add}" =~ ^[0-9]+$ ]]; then
    add=15
  fi
  if [[ ! "${cap}" =~ ^[0-9]+$ ]]; then
    cap=30
  fi
  if [[ "${add}" -gt "${cap}" ]]; then
    printf '%s\n' "${cap}"
  else
    printf '%s\n' "${add}"
  fi
}
