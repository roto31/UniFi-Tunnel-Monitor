#!/usr/bin/env bash
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SHIMS="${ROOT}/tests/shims"
FO="${ROOT}/udm/failover.sh"
GUARD="${ROOT}/udm/guard.sh"
PASS=0
FAIL=0
pass() { PASS=$((PASS + 1)); printf 'PASS  %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf 'FAIL  %s — %s\n' "$1" "$2"; }

chmod +x "${SHIMS}"/* "${FO}" "${GUARD}" 2>/dev/null || true
WORKDIR="$(mktemp -d /tmp/tvfo-drill.XXXXXX)"
export PATH="${SHIMS}:${PATH}"
export SHIM_LOG="${WORKDIR}/shim.log"
export SHIM_IP_RULES="${WORKDIR}/rules"
export SHIM_IPTABLES="${WORKDIR}/ipt"
export SHIM_RP_FILTER_FILE="${WORKDIR}/rp"
export TVFO_DIR="${WORKDIR}"
export TVFO_CONF="${WORKDIR}/site.env"
export TVFO_LOG="${WORKDIR}/failover.log"
export TVFO_STATE="${WORKDIR}/state"
export DRILL_FLAG="${WORKDIR}/drill.flag"
export SHIM_TS_STATUS="${ROOT}/tests/fixtures/ts-status-exits.json"
export SHIM_TS_PING=0
export FAIL_THRESHOLD=4 RECOVER_THRESHOLD=10

cat > "${TVFO_CONF}" <<'EOF'
V30_CIDR="192.0.2.0/24"
V30_IF="br30"
V30_GW="192.0.2.1"
TV_PREF="5199"
TUNNEL_PEER="198.51.100.1"
HOME_WAN_IP="203.0.113.50"
EXIT_NODES="203.0.113.10 203.0.113.11"
INTERVAL="30"
EOF

setup() {
  : > "${SHIM_IP_RULES}"
  : > "${SHIM_IPTABLES}"
  : > "${SHIM_LOG}"
  : > "${TVFO_LOG}"
  : > "${TVFO_STATE}"
  rm -f "${DRILL_FLAG}"
  printf '1\n' > "${SHIM_RP_FILTER_FILE}"
  bash "${GUARD}" up >/dev/null
  export SHIM_PING_198_51_100_1=0
  export SHIM_PING_203_0_113_50=0
  export SHIM_PING_1_1_1_1=0
}

setup
out="$(bash "${FO}" drill-set --vpn-down --home-wan-down --minutes 15)"
if [[ -f "${DRILL_FLAG}" ]] && printf '%s' "${out}" | grep -q 'vpn_down=1' && grep -q 'home_wan_down=1' "${DRILL_FLAG}"; then
  pass "test_drill_set_writes_flag"
else
  fail "test_drill_set_writes_flag" "out=${out} file=$(cat "${DRILL_FLAG}" 2>/dev/null)"
fi

# Real pings would succeed; flag forces both down → home_wan_up=0, vpn fails
mu="$(bash "${FO}" home_wan_up)"
if [[ "${mu}" == "0" ]]; then
  pass "test_drill_forces_home_wan_down"
else
  fail "test_drill_forces_home_wan_down" "home_wan_up=${mu}"
fi

# once with fails=3 should switch
printf 'mode=normal\nfails=3\noks=0\n' > "${TVFO_STATE}"
: > "${SHIM_LOG}"
line="$(bash "${FO}" once 2>/dev/null | tail -n 1)"
if printf '%s' "${line}" | grep -e '-> switch home-wan-down'; then
  pass "test_drill_home_wan_flag_switches"
else
  fail "test_drill_home_wan_flag_switches" "line=${line} log=$(cat "${TVFO_LOG}")"
fi

# vpn-only: vpn down, home WAN up via flag (real home-WAN ping would also be up)
setup
bash "${FO}" drill-set --vpn-down --minutes 10 >/dev/null
# ensure home_wan_down=0 in file
grep -q 'home_wan_down=0' "${DRILL_FLAG}" || fail "test_drill_vpn_only_flag" "home_wan_down not 0"
mu="$(bash "${FO}" home_wan_up)"
printf 'mode=normal\nfails=3\noks=0\n' > "${TVFO_STATE}"
line="$(bash "${FO}" once 2>/dev/null | tail -n 1)"
if [[ "${mu}" == "1" ]] && printf '%s' "${line}" | grep -e '-> stay not-home-wan'; then
  pass "test_drill_vpn_only_stays_not_home_wan"
else
  fail "test_drill_vpn_only_stays_not_home_wan" "mu=${mu} line=${line}"
fi

# expired flag ignored
setup
exp="$(( $(date +%s) - 10 ))"
cat > "${DRILL_FLAG}" <<EOF
vpn_down=1
home_wan_down=1
expires_at=${exp}
EOF
mu="$(bash "${FO}" home_wan_up)"
if [[ "${mu}" == "1" ]] && [[ ! -f "${DRILL_FLAG}" ]]; then
  pass "test_drill_expired_flag_removed"
else
  fail "test_drill_expired_flag_removed" "mu=${mu} exists=$([[ -f ${DRILL_FLAG} ]] && echo y)"
fi

# force-normal clears flag
setup
bash "${FO}" drill-set --vpn-down --home-wan-down --minutes 15 >/dev/null
bash "${FO}" force-normal >/dev/null
if [[ ! -f "${DRILL_FLAG}" ]]; then
  pass "test_force_normal_clears_drill_flag"
else
  fail "test_force_normal_clears_drill_flag" "flag still present"
fi

# minutes capped at 30
setup
out="$(bash "${FO}" drill-set --vpn-down --minutes 99)"
if printf '%s' "${out}" | grep -q 'minutes=30' && grep -q "capped to 30" "${TVFO_LOG}"; then
  pass "test_drill_minutes_capped_at_30"
else
  fail "test_drill_minutes_capped_at_30" "out=${out} log=$(cat "${TVFO_LOG}")"
fi

# stdout decision still works with drill
setup
bash "${FO}" drill-clear >/dev/null
out="$(bash "${FO}" --dry-run once 2>/dev/null)"
if printf '%s' "${out}" | grep -q '^once mode='; then
  pass "test_once_stdout_with_drill_cmds"
else
  fail "test_once_stdout_with_drill_cmds" "out=${out}"
fi

echo "Passed: ${PASS}  Failed: ${FAIL}"
rm -rf "${WORKDIR}"
[[ "${FAIL}" -eq 0 ]]
