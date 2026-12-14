#!/bin/bash
# test-spoke-wanping-awk.sh — spoke WANPING target must survive single-quoted config values.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

pass() { echo "PASS ${1}"; }
fail() { echo "FAIL ${1}: ${2}" >&2; exit 1; }

resolve_wanping_target() {
    local config_path="$1"
    awk -F= '/^REMOTE_WAN_IP=|^REMOTE_DDNS=/{gsub(/"/,""); gsub(/\047/,""); print $2}' "${config_path}" \
        | grep -v '^REPLACE_WITH_' | grep -v '^$' | head -1
}

cat > "${TMP}/config.env" <<'ENV'
REMOTE_WAN_IP='203.0.113.55'
REMOTE_DDNS='example.example.com'
ENV

got="$(resolve_wanping_target "${TMP}/config.env")"
[[ "${got}" == "203.0.113.55" ]] || fail "single-quoted IP" "got=${got}"

cat > "${TMP}/config.env" <<'ENV'
REMOTE_WAN_IP="203.0.113.66"
ENV

got="$(resolve_wanping_target "${TMP}/config.env")"
[[ "${got}" == "203.0.113.66" ]] || fail "double-quoted IP" "got=${got}"

pass "spoke_wanping_target_strips_quotes"