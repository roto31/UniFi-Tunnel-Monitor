#!/usr/bin/env bash
# Shared UDM helpers. Source from other scripts in this directory.
# bash, set -u, no colors.

set -u

TVFO_DIR="${TVFO_DIR:-/data/tv-failover}"
TVFO_CONF="${TVFO_CONF:-${TVFO_DIR}/site.env}"
TVFO_LOG="${TVFO_LOG:-${TVFO_DIR}/failover.log}"
TVFO_STATE="${TVFO_STATE:-${TVFO_DIR}/state}"
DRILL_FLAG="${DRILL_FLAG:-${TVFO_DIR}/drill.flag}"
DRILL_MAX_MINUTES=30

TAILNET_PREF=5255
GUARD_PREF=5260
# One-TV route test only: rest of V30_CIDR jumps to the nop, ahead of catch-all 5270.
# Task 4 whole-VLAN apply must not install this preference.
HOLD_PREF=5265
ANCHOR_PREF=5280
TAILNET_V4="100.64.0.0/10"
TAILNET_V6="fd7a:115c:a1e0::/48"
TS_TABLE=52

load_config() {
  if [[ ! -f "${TVFO_CONF}" ]]; then
    echo "missing config ${TVFO_CONF}" >&2
    return 1
  fi
  # shellcheck disable=SC1090
  set -a
  # shellcheck disable=SC1091
  . "${TVFO_CONF}"
  set +a
  : "${V30_CIDR:?V30_CIDR required}"
}

log() {
  local msg="$*" dir sz
  dir="$(dirname "${TVFO_LOG}")"
  mkdir -p "${dir}" 2>/dev/null || true
  if [[ -f "${TVFO_LOG}" ]]; then
    sz="$(wc -c < "${TVFO_LOG}" | tr -d ' ')"
    if [[ "${sz:-0}" -gt 1048576 ]]; then
      mv "${TVFO_LOG}" "${TVFO_LOG}.1" 2>/dev/null || true
    fi
  fi
  printf '%s %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "${msg}" >> "${TVFO_LOG}"
}

_rule4() { ip -4 rule show pref "$1" 2>/dev/null || true; }
_rule6() { ip -6 rule show pref "$1" 2>/dev/null || true; }

guard_present() {
  load_config || return 1
  _rule4 "${TAILNET_PREF}" | grep -q "to ${TAILNET_V4}" || return 1
  _rule4 "${GUARD_PREF}" | grep -q "not from ${V30_CIDR}" || return 1
  _rule4 "${ANCHOR_PREF}" | grep -Eq 'nop' || return 1
  _rule6 "${TAILNET_PREF}" | grep -q "to ${TAILNET_V6}" || return 1
  _rule6 "${GUARD_PREF}" | grep -q "goto ${ANCHOR_PREF}" || return 1
  _rule6 "${ANCHOR_PREF}" | grep -Eq 'nop' || return 1
  return 0
}
