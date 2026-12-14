#!/usr/bin/env bash
# Template coverage for human-readable failover emails.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FO="${ROOT}/udm/failover.sh"
PASS=0
FAIL=0
pass() { PASS=$((PASS + 1)); printf 'PASS  %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf 'FAIL  %s — %s\n' "$1" "$2"; }

WORKDIR="$(mktemp -d /tmp/tvfo-email.XXXXXX)"
export TVFO_DIR="${WORKDIR}"
export TVFO_CONF="${WORKDIR}/site.env"
export TVFO_LOG="${WORKDIR}/failover.log"
export TVFO_STATE="${WORKDIR}/state"
export TVFO_EMAIL_TIME="Sun Dec 13, 4:22 PM CST"
export EMAIL_HELPER="${WORKDIR}/send-email.sh"
EMAIL_LOG="${WORKDIR}/email.log"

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
EXIT_NODE_NAMES="Primary Exit|Backup Exit"
INTERVAL="30"
FAIL_THRESHOLD="4"
RECOVER_THRESHOLD="10"
EOF

cat > "${EMAIL_HELPER}" <<EOF
#!/usr/bin/env bash
printf 'SUBJECT:%s\n' "\$1" >> "${EMAIL_LOG}"
printf 'BODY<<EOF\n%s\nEOF\n' "\$2" >> "${EMAIL_LOG}"
EOF
chmod +x "${EMAIL_HELPER}" "${FO}"

preview() {
  bash "${FO}" preview-email "$@"
}

assert_contains() {
  local name="$1" hay="$2" needle="$3"
  if printf '%s' "${hay}" | grep -F -- "${needle}" >/dev/null; then
    pass "${name}"
  else
    fail "${name}" "missing '${needle}' in: ${hay}"
  fi
}

assert_not_contains() {
  local name="$1" hay="$2" needle="$3"
  if printf '%s' "${hay}" | grep -F -- "${needle}" >/dev/null; then
    fail "${name}" "unexpected '${needle}' in: ${hay}"
  else
    pass "${name}"
  fi
}

# --- switch ---
out="$(preview switch 203.0.113.10 home-wan-down)"
assert_contains "test_email_switch_subject" "${out}" "[UDM] Apple TVs moved to Tailscale"
assert_not_contains "test_email_switch_no_drill" "${out}" "[DRILL]"
assert_contains "test_email_switch_merged" "${out}" \
  "Her Apple TVs switched to Tailscale through Primary Exit because the VPN is down."
assert_contains "test_email_switch_friendly" "${out}" "Primary Exit"
assert_contains "test_email_switch_means" "${out}" "until home ISP and the VPN recover"
assert_contains "test_email_switch_local_time" "${out}" "Sun Dec 13, 4:22 PM CST"
assert_contains "test_email_switch_details" "${out}" "exit=203.0.113.10"
assert_contains "test_email_switch_details_reason" "${out}" "reason=home-wan-down"
assert_contains "test_email_switch_details_label" "${out}" "Details"
assert_not_contains "test_email_switch_no_her_home_isp" "${out}" "Her home ISP"

# --- return / recovered ---
out="$(preview return vpn-back 10)"
assert_contains "test_email_return_subject" "${out}" "[UDM] Apple TVs back on VPN"
assert_contains "test_email_return_recovered" "${out}" "The VPN is back and passed 10 checks in a row"
assert_contains "test_email_return_means" "${out}" "normal VPN path again"
assert_contains "test_email_return_details" "${out}" "reason=vpn-back"

# --- return exit-lost ---
out="$(preview return exit-lost 0)"
assert_contains "test_email_return_exit_lost" "${out}" "Every Tailscale exit node stopped answering"

# --- blocked ---
out="$(preview blocked no-exit-node)"
assert_contains "test_email_blocked_subject" "${out}" "[UDM] Failover blocked: no exit node online"
assert_contains "test_email_blocked_words" "${out}" "No Tailscale exit node was online and answering"
assert_contains "test_email_blocked_stream" "${out}" "Her Apple TVs probably can't stream until this is fixed."
assert_contains "test_email_blocked_action" "${out}" "Primary Exit and Backup Exit"

# --- exit-change ---
out="$(preview exit-change 203.0.113.10 203.0.113.11)"
assert_contains "test_email_exit_change_subject" "${out}" "[UDM] Apple TVs moved from Primary Exit to Backup Exit"
assert_contains "test_email_exit_change_happened" "${out}" \
  "Apple TVs moved from Primary Exit to Backup Exit: Primary Exit stopped answering."
assert_contains "test_email_exit_change_means" "${out}" "exit node changed to Backup Exit"
assert_contains "test_email_exit_change_details" "${out}" "from=203.0.113.10"
assert_contains "test_email_exit_change_details_to" "${out}" "to=203.0.113.11"

# --- ddns ---
out="$(preview ddns home.example.com 198.51.100.9 203.0.113.50)"
assert_contains "test_email_ddns_subject" "${out}" "[UDM] Home WAN address may have changed"
assert_contains "test_email_ddns_happened" "${out}" "now resolves to 198.51.100.9"
assert_contains "test_email_ddns_details" "${out}" "HOME_WAN_IP=203.0.113.50"

# --- unmapped IP falls back ---
out="$(preview switch 203.0.113.99 home-wan-down)"
assert_contains "test_email_fallback_ip" "${out}" "203.0.113.99"

# --- home-wan-down / vpn-down plain words (mapper in failover.sh) ---
plain_home_wan="$(grep -F 'home-wan-down)' "${FO}" | head -n1)"
assert_contains "test_email_home_wan_down_plain" "${plain_home_wan}" \
  "The home end of the VPN (home ISP) isn't answering, so the VPN is down"
assert_not_contains "test_email_home_wan_down_not_her" "${plain_home_wan}" "Her home ISP"
plain_vpn="$(grep -F 'vpn-down)' "${FO}" | head -n1)"
assert_contains "test_email_vpn_down_words" "${plain_vpn}" "The site-to-site VPN is down"

# --- [DRILL] prefix ---
expires=$(( $(date +%s) + 600 ))
cat > "${WORKDIR}/drill.flag" <<EOF
vpn_down=1
home_wan_down=1
expires_at=${expires}
EOF
out="$(preview switch 203.0.113.10 home-wan-down)"
assert_contains "test_email_drill_subject" "${out}" "[DRILL] [UDM] Apple TVs moved to Tailscale"
assert_contains "test_email_drill_body" "${out}" "This is a drill (simulated outage)"
rm -f "${WORKDIR}/drill.flag"

# --- reason mapper via preview return recovered alias ---
out="$(preview return recovered 10)"
assert_contains "test_email_recovered_alias" "${out}" "passed 10 checks in a row"

printf '\n%d passed, %d failed\n' "${PASS}" "${FAIL}"
[[ "${FAIL}" -eq 0 ]]
