#!/usr/bin/env bash
# ip rule guard: keep non-VLAN-30 traffic off Tailscale table 52.
# Usage: guard.sh up | down | check
set -u

SELF="$(cd "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
. "${SELF}/common.sh"

_add4() {
  local pref="$1"
  shift
  if ip -4 rule show pref "${pref}" 2>/dev/null | grep -q .; then
    return 0
  fi
  ip -4 rule add pref "${pref}" "$@"
}

_add6() {
  local pref="$1"
  shift
  if ip -6 rule show pref "${pref}" 2>/dev/null | grep -q .; then
    return 0
  fi
  ip -6 rule add pref "${pref}" "$@"
}

_del4() {
  ip -4 rule del pref "$1" 2>/dev/null || true
}

_del6() {
  ip -6 rule del pref "$1" 2>/dev/null || true
}

cmd_up() {
  load_config || return 1
  _add4 "${TAILNET_PREF}" to "${TAILNET_V4}" lookup "${TS_TABLE}"
  _add4 "${GUARD_PREF}" not from "${V30_CIDR}" goto "${ANCHOR_PREF}"
  _add4 "${ANCHOR_PREF}" nop
  _add6 "${TAILNET_PREF}" to "${TAILNET_V6}" lookup "${TS_TABLE}"
  _add6 "${GUARD_PREF}" goto "${ANCHOR_PREF}"
  _add6 "${ANCHOR_PREF}" nop
  log "guard up"
}

cmd_down() {
  load_config || return 1
  _del4 "${TAILNET_PREF}"
  _del4 "${GUARD_PREF}"
  _del4 "${ANCHOR_PREF}"
  _del6 "${TAILNET_PREF}"
  _del6 "${GUARD_PREF}"
  _del6 "${ANCHOR_PREF}"
  log "guard down"
}

cmd_check() {
  guard_present
}

case "${1:-}" in
  up) cmd_up ;;
  down) cmd_down ;;
  check) cmd_check ;;
  *)
    echo "Usage: $0 up|down|check" >&2
    exit 2
    ;;
esac
