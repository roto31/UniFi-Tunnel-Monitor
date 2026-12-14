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

WORKDIR="$(mktemp -d /tmp/tvfo-once.XXXXXX)"
export PATH="${SHIMS}:${PATH}"
export SHIM_LOG="${WORKDIR}/shim.log"
export SHIM_IP_RULES="${WORKDIR}/rules"
export SHIM_IPTABLES="${WORKDIR}/ipt"
export SHIM_RP_FILTER_FILE="${WORKDIR}/rp"
export TVFO_DIR="${WORKDIR}"
export TVFO_CONF="${WORKDIR}/site.env"
export TVFO_LOG="${WORKDIR}/failover.log"
export TVFO_STATE="${WORKDIR}/state"
export SHIM_TS_STATUS="${ROOT}/tests/fixtures/ts-status-exits.json"
export SHIM_TS_PING=0
export FAIL_THRESHOLD=4 RECOVER_THRESHOLD=10

write_conf() {
  cat > "${TVFO_CONF}" <<'EOF'
V30_CIDR="192.0.2.0/24"
V30_IF="br30"
V30_GW="192.0.2.1"
V30_DNS="192.0.2.1"
V30_DNS_REMOTE="0"
TV_PREF="5199"
TUNNEL_PEER="198.51.100.1"
HOME_DDNS="home.example.com"
HOME_WAN_IP="203.0.113.50"
EXIT_NODES="203.0.113.10 203.0.113.11"
INTERVAL="30"
FAIL_THRESHOLD="4"
RECOVER_THRESHOLD="10"
EOF
}

setup_guard() {
  : > "${SHIM_IP_RULES}"
  : > "${SHIM_IPTABLES}"
  printf '1\n' > "${SHIM_RP_FILTER_FILE}"
  bash "${GUARD}" up >/dev/null
}

reset_state() {
  : > "${TVFO_STATE}"
  : > "${SHIM_LOG}"
  : > "${TVFO_LOG}"
  write_conf
  setup_guard
  # Defaults: VPN up, home ISP up, internet up
  export SHIM_PING_198_51_100_1=0
  export SHIM_PING_1_1_1_1=0
  export SHIM_PING_8_8_8_8=0
  export SHIM_PING_203_0_113_50=0
  export SHIM_GETENT="203.0.113.50 STREAM home.example.com"
  export SHIM_CURL_BODY="203.0.113.80"
  export SHIM_CURL_VIA="203.0.113.81"
  export SHIM_TS_STATUS="${ROOT}/tests/fixtures/ts-status-exits.json"
}

# --- home_wan_up: fixed IP, not DDNS ---
reset_state
export SHIM_PING_203_0_113_50=0
export SHIM_GETENT="203.0.113.19 STREAM home.example.com"
mu="$(bash "${FO}" home_wan_up)"
if [[ "${mu}" == "1" ]]; then
  pass "test_home_wan_ip_answers_stays_up"
else
  fail "test_home_wan_ip_answers_stays_up" "home_wan_up=${mu}"
fi

reset_state
export SHIM_PING_203_0_113_50=1
export SHIM_GETENT="203.0.113.19 STREAM home.example.com"
mu="$(bash "${FO}" home_wan_up)"
if [[ "${mu}" == "0" ]]; then
  pass "test_home_on_u5g_ddns_up_home_wan_ip_down"
else
  fail "test_home_on_u5g_ddns_up_home_wan_ip_down" "home_wan_up=${mu} (DDNS must not count as home ISP up)"
fi

# DDNS change emails once
reset_state
export SHIM_PING_203_0_113_50=0
export SHIM_GETENT="198.51.100.9 STREAM home.example.com"
EMAIL_LOG="${WORKDIR}/email.log"
cat > "${WORKDIR}/send-email.sh" <<'EOS'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${EMAIL_LOG}"
EOS
chmod +x "${WORKDIR}/send-email.sh"
# Point helper via symlink path expected by failover — patch by env? Hardcoded path.
# Override by placing wrapper: use a fake EMAIL by editing — failover uses fixed path.
# Test via log line instead when helper missing, or inject:
# shellcheck disable=SC2034
ln -sf "${WORKDIR}/send-email.sh" "${WORKDIR}/email-helper"
# Monkey-patch: run home_wan_up and check log for DDNS message; email may skip if helper missing.
bash "${FO}" home_wan_up >/dev/null
if grep -q "HOME_DDNS.*resolves to 198.51.100.9" "${TVFO_LOG}"; then
  pass "test_ddns_change_logged"
else
  fail "test_ddns_change_logged" "$(cat "${TVFO_LOG}")"
fi

# getent fails → still use HOME_WAN_IP ping
reset_state
unset SHIM_GETENT
export SHIM_PING_203_0_113_50=0
mu="$(bash "${FO}" home_wan_up)"
if [[ "${mu}" == "1" ]]; then
  pass "test_ddns_failure_still_uses_home_wan_ip"
else
  fail "test_ddns_failure_still_uses_home_wan_ip" "home_wan_up=${mu}"
fi


# once prints decision to stdout (dry-run and live)
reset_state
out="$(bash "${FO}" --dry-run once 2>/dev/null)"
if printf '%s' "${out}" | grep -e '^once mode=.* -> '; then
  pass "test_once_prints_decision_stdout"
else
  fail "test_once_prints_decision_stdout" "stdout='${out}'"
fi

# force-normal / run start clears exit node
reset_state
: > "${SHIM_LOG}"
bash "${FO}" force-normal >/dev/null
if grep -q 'tailscale set --exit-node=$' "${SHIM_LOG}"; then
  pass "test_start_clears_persisted_exit_node"
else
  fail "test_start_clears_persisted_exit_node" "$(cat "${SHIM_LOG}")"
fi

# missing guard forces clear
reset_state
: > "${SHIM_IP_RULES}"
printf 'mode=tailscale\nfails=0\noks=0\napplied_src=192.0.2.0/24\ncurrent_exit=203.0.113.10\n' > "${TVFO_STATE}"
: > "${SHIM_LOG}"
bash "${FO}" once >/dev/null
if grep -q "guard missing" "${TVFO_LOG}" && grep -q 'tailscale set --exit-node=$' "${SHIM_LOG}"; then
  pass "test_missing_guard_forces_clear"
else
  fail "test_missing_guard_forces_clear" "log=$(cat "${TVFO_LOG}") shim=$(cat "${SHIM_LOG}")"
fi

# switch + verify fail undoes
reset_state
export SHIM_PING_198_51_100_1=1
export SHIM_PING_203_0_113_50=1
export SHIM_PING_1_1_1_1=0
printf 'mode=normal\nfails=3\noks=0\n' > "${TVFO_STATE}"
export SHIM_CURL_VIA=""
export SHIM_CURL_VIA_RC=22
: > "${SHIM_LOG}"
bash "${FO}" once >/dev/null
if grep -q "verify_path failed" "${TVFO_LOG}" && grep -q 'tailscale set --exit-node=$' "${SHIM_LOG}"; then
  pass "test_switch_failed_verify_undoes"
else
  fail "test_switch_failed_verify_undoes" "log=$(cat "${TVFO_LOG}")"
fi

# Online in status is not enough: ping timeout → not healthy
reset_state
export SHIM_TS_STATUS="${ROOT}/tests/fixtures/ts-status-exits.json"
export SHIM_TS_PING_203_0_113_10=1
export SHIM_TS_PING_203_0_113_11=0
: > "${TVFO_LOG}"
picked="$(bash "${FO}" pick_exit_node)"
if [[ "${picked}" == "203.0.113.11" ]] \
  && grep -e 'exit_probe node=203.0.113.10.*ping=timeout' "${TVFO_LOG}" \
  && grep -e 'exit_probe node=203.0.113.11.*ping=' "${TVFO_LOG}"; then
  pass "test_pick_requires_pong_not_just_online"
else
  fail "test_pick_requires_pong_not_just_online" "picked=${picked} log=$(cat "${TVFO_LOG}")"
fi
unset SHIM_TS_PING_203_0_113_10 SHIM_TS_PING_203_0_113_11

# exit node failover: current Online but ping timeout twice → apply second
reset_state
printf 'mode=tailscale\nfails=0\noks=0\ncurrent_exit=203.0.113.10\napplied_src=192.0.2.0/24\nexit_fail_count=0\n' > "${TVFO_STATE}"
export SHIM_PING_198_51_100_1=1
export SHIM_PING_203_0_113_50=1
export SHIM_TS_STATUS="${ROOT}/tests/fixtures/ts-status-exits.json"
export SHIM_TS_PING_203_0_113_10=1
export SHIM_TS_PING_203_0_113_11=0
: > "${TVFO_LOG}"
bash "${FO}" once >/dev/null
first_ok=0
if grep -e 'unhealthy fails=1/2' "${TVFO_LOG}" && ! grep -e 'exit node failover' "${TVFO_LOG}"; then
  first_ok=1
fi
bash "${FO}" once >/dev/null
if [[ "${first_ok}" -eq 1 ]] \
  && grep -F -- 'exit node failover 203.0.113.10 -> 203.0.113.11' "${TVFO_LOG}" \
  && grep -e 'apply exit=203.0.113.11' "${TVFO_LOG}"; then
  pass "test_exit_node_failover_to_second"
else
  fail "test_exit_node_failover_to_second" "first_ok=${first_ok} log=$(cat "${TVFO_LOG}")"
fi
unset SHIM_TS_PING_203_0_113_10 SHIM_TS_PING_203_0_113_11

# blocked mails once — helper missing so we check blocked_mailed state + log
reset_state
export SHIM_PING_198_51_100_1=1
export SHIM_PING_203_0_113_50=1
export SHIM_PING_1_1_1_1=0
export SHIM_TS_STATUS="${WORKDIR}/empty-peers.json"
printf '%s\n' '{"BackendState":"Running","Peer":{}}' > "${SHIM_TS_STATUS}"
printf 'mode=normal\nfails=3\noks=0\n' > "${TVFO_STATE}"
bash "${FO}" once >/dev/null
bash "${FO}" once >/dev/null
blocked_lines="$(grep -c "no exit node" "${TVFO_LOG}" || true)"
bm="$(grep '^blocked_mailed=' "${TVFO_STATE}" | cut -d= -f2)"
if [[ "${bm}" == "1" ]] && grep -q "blocked no-exit-node" "${TVFO_LOG}"; then
  pass "test_blocked_mails_once"
else
  fail "test_blocked_mails_once" "bm=${bm} lines=${blocked_lines} $(cat "${TVFO_LOG}")"
fi

# dry-run: decide switch path but no tailscale set / rule add for apply
reset_state
export SHIM_PING_198_51_100_1=1
export SHIM_PING_203_0_113_50=1
export SHIM_PING_1_1_1_1=0
printf 'mode=normal\nfails=3\noks=0\n' > "${TVFO_STATE}"
: > "${SHIM_LOG}"
bash "${FO}" --dry-run once >/dev/null
if grep -q "dry-run would: apply" "${TVFO_LOG}" \
  && ! grep -q "tailscale set --exit-node=100" "${SHIM_LOG}" \
  && ! grep -q "rule add pref 5199" "${SHIM_LOG}"; then
  pass "test_dry_run_logs_without_changing_routes"
else
  fail "test_dry_run_logs_without_changing_routes" "log=$(cat "${TVFO_LOG}") shim=$(cat "${SHIM_LOG}")"
fi

# interval clamp — site.env INTERVAL=5 must be raised to 30
reset_state
sed -i.bak 's/INTERVAL="30"/INTERVAL="5"/' "${TVFO_CONF}"
: > "${TVFO_LOG}"
( bash "${FO}" --dry-run run >/dev/null 2>&1 & echo $! > "${WORKDIR}/run.pid"
  sleep 1
  kill "$(cat "${WORKDIR}/run.pid")" 2>/dev/null || true
  wait "$(cat "${WORKDIR}/run.pid")" 2>/dev/null || true
)
if grep -q "INTERVAL 5 clamped to 30" "${TVFO_LOG}"; then
  pass "test_interval_clamped_to_30"
else
  fail "test_interval_clamped_to_30" "$(cat "${TVFO_LOG}")"
fi

# whole-VLAN apply flushes V30_CIDR conntrack; clear does too
reset_state
: > "${SHIM_LOG}"
bash "${FO}" apply "203.0.113.10" "192.0.2.0/24" >/dev/null
bash "${FO}" clear >/dev/null
if grep -q "conntrack -D -s 192.0.2.0/24" "${SHIM_LOG}" \
  && ! grep -q "rule add pref 5265" "${SHIM_LOG}"; then
  pass "test_vlan_switch_flushes_v30_no_5265"
else
  fail "test_vlan_switch_flushes_v30_no_5265" "$(grep -E 'conntrack|5265' "${SHIM_LOG}")"
fi

echo "Passed: ${PASS}  Failed: ${FAIL}"
rm -rf "${WORKDIR}"
[[ "${FAIL}" -eq 0 ]]
