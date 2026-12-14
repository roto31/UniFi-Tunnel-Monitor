#!/usr/bin/env bash
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FO="${ROOT}/udm/failover.sh"
PASS=0
FAIL=0
pass() { PASS=$((PASS + 1)); printf 'PASS  %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf 'FAIL  %s — %s\n' "$1" "$2"; }

export FAIL_THRESHOLD=4 RECOVER_THRESHOLD=10
export TVFO_DIR="$(mktemp -d /tmp/tvfo-decide.XXXXXX)"
export TVFO_CONF="${TVFO_DIR}/site.env"
export TVFO_LOG="${TVFO_DIR}/log"
export TVFO_STATE="${TVFO_DIR}/state"
cat > "${TVFO_CONF}" <<'EOF'
V30_CIDR="192.0.2.0/24"
V30_IF="br30"
TV_PREF="5199"
HOME_WAN_IP="203.0.113.50"
EOF

expect() {
  local name="$1" want="$2"
  shift 2
  local got
  got="$(bash "${FO}" decide "$@")"
  if [[ "${got}" == "${want}" ]]; then
    pass "${name}"
  else
    fail "${name}" "want='${want}' got='${got}'"
  fi
}

expect "decide vpn-ok resets" "stay vpn-ok 0 0" normal 1 1 1 1 3 0
expect "decide home-wan-down switches" "switch home-wan-down 4 0" normal 0 1 0 1 3 0
expect "decide vpn-down home-wan-up no switch" "stay not-home-wan 4 0" normal 0 1 1 1 3 0
expect "decide no-internet" "stay no-internet 4 0" normal 0 0 0 1 3 0
expect "decide blocked no-exit" "blocked no-exit-node 4 0" normal 0 1 0 0 3 0
expect "decide return vpn-back" "return vpn-back 0 10" tailscale 1 1 1 1 0 9
expect "decide stay vpn-down on tailscale" "stay vpn-down 0 0" tailscale 0 1 0 1 0 5
expect "decide return exit-lost" "return exit-lost 0 0" tailscale 0 1 0 0 0 0

# Flapping VPN: 0,0,0,1,0,0,0 — never reaches 4 consecutive fails.
fails=0 oks=0 action="" reason=""
for vpn in 0 0 0 1 0 0 0; do
  out="$(bash "${FO}" decide normal "${vpn}" 1 0 1 "${fails}" "${oks}")"
  action="${out%% *}"
  rest="${out#* }"
  reason="${rest%% *}"
  rest="${rest#* }"
  fails="${rest%% *}"
  oks="${rest#* }"
  if [[ "${action}" == "switch" ]]; then
    fail "test_flapping_vpn_never_switches" "switched at vpn=${vpn} out=${out}"
    break
  fi
done
if [[ "${action}" != "switch" ]]; then
  pass "test_flapping_vpn_never_switches"
fi

# home ISP IP answers → stay (even if DDNS would say something else — decide only sees home_wan_up=1).
expect "decide home_wan_ip_up stays" "stay not-home-wan 4 0" normal 0 1 1 1 3 0
# home ISP IP down (home on U5G) + DDNS irrelevant → switch when exit ok.
expect "decide home_wan_ip_down_u5g switches" "switch home-wan-down 4 0" normal 0 1 0 1 3 0

echo "Passed: ${PASS}  Failed: ${FAIL}"
rm -rf "${TVFO_DIR}"
[[ "${FAIL}" -eq 0 ]]
