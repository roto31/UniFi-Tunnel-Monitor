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
WORKDIR="$(mktemp -d /tmp/tvfo-apply-test.XXXXXX)"
export PATH="${SHIMS}:${PATH}"
export SHIM_LOG="${WORKDIR}/shim.log"
export SHIM_IP_RULES="${WORKDIR}/rules"
export SHIM_IPTABLES="${WORKDIR}/ipt"
export SHIM_RP_FILTER_FILE="${WORKDIR}/rp"
export TVFO_CONF="${WORKDIR}/site.env"
export TVFO_DIR="${WORKDIR}"
export TVFO_LOG="${WORKDIR}/failover.log"
export TVFO_STATE="${WORKDIR}/state"
cat > "${TVFO_CONF}" <<'EOF'
V30_CIDR="192.0.2.0/24"
V30_IF="br30"
V30_GW="192.0.2.1"
V30_DNS="192.0.2.1"
V30_DNS_REMOTE="0"
TV_PREF="5199"
TEST_TV_IP="192.0.2.20"
DNS_FAILOVER_RESOLVER="1.1.1.1"
EOF
NODE="203.0.113.10"
SRC="192.0.2.20/32"

setup_guard() {
  : > "${SHIM_IP_RULES}"
  : > "${SHIM_IPTABLES}"
  : > "${SHIM_LOG}"
  printf '1\n' > "${SHIM_RP_FILTER_FILE}"
  bash "${GUARD}" up >/dev/null
  : > "${SHIM_LOG}"
}

setup_guard

if [[ ! -f "${FO}" ]]; then
  fail "failover.sh present" "missing"
  echo "Passed: ${PASS}  Failed: ${FAIL}"
  exit 1
fi

bash "${FO}" apply "${NODE}" "${SRC}" >/dev/null
if grep -q "tailscale set --exit-node=${NODE} --exit-node-allow-lan-access=true" "${SHIM_LOG}" \
  && grep -q "ip -4 rule add pref 5199 from ${SRC} lookup 52" "${SHIM_LOG}" \
  && grep -q "iptables -t nat -I POSTROUTING 1 -s ${SRC} -o tailscale0 -j MASQUERADE -m comment --comment tv-failover" "${SHIM_LOG}"; then
  pass "test_apply_adds_rule_nat_and_clamp"
else
  fail "test_apply_adds_rule_nat_and_clamp" "log=$(cat "${SHIM_LOG}")"
fi

if grep -q "TCPMSS --clamp-mss-to-pmtu" "${SHIM_LOG}" && grep -q -- "-t mangle" "${SHIM_LOG}"; then
  pass "test_apply_adds_mss_clamp"
else
  fail "test_apply_adds_mss_clamp" "log=$(cat "${SHIM_LOG}")"
fi

: > "${SHIM_IP_RULES}"
: > "${SHIM_LOG}"
set +e
bash "${FO}" apply "${NODE}" "${SRC}" >/dev/null 2>&1
rc=$?
set -e
if [[ "${rc}" -eq 2 ]] && ! grep -q "tailscale set" "${SHIM_LOG}"; then
  pass "test_apply_refuses_without_guard"
else
  fail "test_apply_refuses_without_guard" "rc=${rc} log=$(cat "${SHIM_LOG}")"
fi

setup_guard
bash "${FO}" apply "${NODE}" "${SRC}" >/dev/null
: > "${SHIM_LOG}"
bash "${FO}" apply "${NODE}" "${SRC}" >/dev/null
adds="$(grep -c "rule add pref 5199" "${SHIM_LOG}" || true)"
hold="$(grep -c "rule add pref 5265" "${SHIM_LOG}" || true)"
ins="$(grep -c " -I POSTROUTING " "${SHIM_LOG}" || true)"
if [[ "${adds}" -eq 0 && "${hold}" -eq 0 && "${ins}" -eq 0 ]]; then
  pass "test_apply_twice_is_idempotent"
else
  fail "test_apply_twice_is_idempotent" "adds=${adds} hold=${hold} ins=${ins} $(cat "${SHIM_LOG}")"
fi

setup_guard
bash "${FO}" apply "${NODE}" "${SRC}" >/dev/null
bash "${FO}" clear >/dev/null
if grep -q "tailscale set --exit-node=" "${SHIM_LOG}" \
  && ! grep -q "comment tv-failover" "${SHIM_IPTABLES}"; then
  if ip -4 rule show pref 5199 | grep -q .; then
    fail "test_clear_removes_everything" "TV_PREF rule still present"
  elif ip -4 rule show pref 5265 | grep -q .; then
    fail "test_clear_removes_everything" "5265 rule still present"
  else
    pass "test_clear_removes_everything"
  fi
else
  fail "test_clear_removes_everything" "ipt=$(cat "${SHIM_IPTABLES}") log=$(tail -n 20 "${SHIM_LOG}")"
fi

setup_guard
if bash "${FO}" clear >/dev/null; then
  pass "test_clear_when_nothing_applied_succeeds"
else
  fail "test_clear_when_nothing_applied_succeeds" "nonzero"
fi

setup_guard
sed -i.bak 's/V30_DNS_REMOTE="0"/V30_DNS_REMOTE="1"/' "${TVFO_CONF}"
: > "${SHIM_LOG}"
bash "${FO}" apply "${NODE}" "${SRC}" >/dev/null
if grep -q "DNAT --to-destination 1.1.1.1" "${SHIM_LOG}" && grep -q -- "--dport 53" "${SHIM_LOG}"; then
  pass "test_apply_redirects_dns_when_remote"
else
  fail "test_apply_redirects_dns_when_remote" "$(cat "${SHIM_LOG}")"
fi

setup_guard
sed -i.bak 's/V30_DNS_REMOTE="1"/V30_DNS_REMOTE="0"/' "${TVFO_CONF}" 2>/dev/null || true
grep -q 'V30_DNS_REMOTE="0"' "${TVFO_CONF}" || echo 'V30_DNS_REMOTE="0"' >> "${TVFO_CONF}"
# ensure 0
if grep -q 'V30_DNS_REMOTE="1"' "${TVFO_CONF}"; then
  printf '%s\n' "$(grep -v V30_DNS_REMOTE "${TVFO_CONF}")" > "${TVFO_CONF}.n"
  echo 'V30_DNS_REMOTE="0"' >> "${TVFO_CONF}.n"
  mv "${TVFO_CONF}.n" "${TVFO_CONF}"
fi
: > "${SHIM_LOG}"
bash "${FO}" apply "${NODE}" "${SRC}" >/dev/null
if grep -q "DNAT" "${SHIM_LOG}"; then
  fail "test_apply_no_dns_redirect_when_local" "unexpected DNAT"
else
  pass "test_apply_no_dns_redirect_when_local"
fi

setup_guard
: > "${SHIM_LOG}"
bash "${FO}" apply "${NODE}" "${SRC}" >/dev/null
bash "${FO}" clear >/dev/null
if grep -q "conntrack -D -s ${SRC}" "${SHIM_LOG}" \
  && grep -q "conntrack -D -s 192.0.2.20" "${SHIM_LOG}" \
  && ! grep -q "conntrack -D -s 192.0.2.0/24" "${SHIM_LOG}"; then
  pass "test_apply_and_clear_flush_conntrack"
else
  fail "test_apply_and_clear_flush_conntrack" "$(grep conntrack "${SHIM_LOG}" || true)"
fi

setup_guard
printf '1\n' > "${SHIM_RP_FILTER_FILE}"
bash "${FO}" apply "${NODE}" "${SRC}" >/dev/null
rp="$(cat "${SHIM_RP_FILTER_FILE}")"
if [[ "${rp}" != "2" ]]; then
  fail "test_rp_filter_loosened_and_restored" "after apply rp=${rp}"
else
  bash "${FO}" clear >/dev/null
  rp="$(cat "${SHIM_RP_FILTER_FILE}")"
  if [[ "${rp}" == "1" ]]; then
    pass "test_rp_filter_loosened_and_restored"
  else
    fail "test_rp_filter_loosened_and_restored" "after clear rp=${rp}"
  fi
fi

lineno() { grep -n "$1" "${SHIM_LOG}" | head -n 1 | cut -d: -f1; }

setup_guard
: > "${SHIM_LOG}"
bash "${FO}" apply "${NODE}" "${SRC}" >/dev/null
n5199="$(lineno "rule add pref 5199")"
n5265="$(lineno "rule add pref 5265 from 192.0.2.0/24 goto 5280")"
nmasq="$(lineno " -I POSTROUTING 1 -s ${SRC} ")"
nexit="$(lineno "tailscale set --exit-node=${NODE}")"
if [[ -n "${n5199}" && -n "${n5265}" && -n "${nmasq}" && -n "${nexit}" \
  && "${n5199}" -lt "${n5265}" && "${n5265}" -lt "${nmasq}" && "${nmasq}" -lt "${nexit}" ]]; then
  pass "test_apply_order_rules_then_nat_then_exit_node"
else
  fail "test_apply_order_rules_then_nat_then_exit_node" "5199=${n5199} 5265=${n5265} masq=${nmasq} exit=${nexit}"
fi

: > "${SHIM_LOG}"
bash "${FO}" clear >/dev/null
nexit="$(grep -n 'tailscale set --exit-node=$' "${SHIM_LOG}" | head -n 1 | cut -d: -f1)"
ndel="$(lineno "rule del pref 5199")"
nhold="$(lineno "rule del pref 5265")"
ndrop="$(lineno "iptables -t nat -D POSTROUTING")"
if [[ -n "${nexit}" && -n "${ndel}" && -n "${nhold}" && -n "${ndrop}" \
  && "${nexit}" -lt "${ndel}" && "${ndel}" -lt "${nhold}" && "${nhold}" -lt "${ndrop}" ]] \
  && ! grep -q "conntrack -D -s 192.0.2.0/24" "${SHIM_LOG}"; then
  pass "test_clear_exit_node_before_rules"
else
  fail "test_clear_exit_node_before_rules" "exit=${nexit} del=${ndel} hold=${nhold} drop=${ndrop}"
fi

setup_guard
: > "${SHIM_LOG}"
bash "${FO}" apply "${NODE}" "192.0.2.0/24" >/dev/null
if grep -q "pref 5265" "${SHIM_LOG}"; then
  fail "test_vlan_apply_has_no_5265" "5265 was installed for the whole VLAN"
elif grep -q -- "-s 192.0.2.0/24 -o tailscale0 -j MASQUERADE" "${SHIM_LOG}" \
  && grep -q -- "-s 192.0.2.0/24 -o tailscale0 -p tcp" "${SHIM_LOG}"; then
  pass "test_vlan_apply_has_no_5265"
else
  fail "test_vlan_apply_has_no_5265" "$(grep -E '5265|MASQUERADE|TCPMSS' "${SHIM_LOG}")"
fi
bash "${FO}" clear >/dev/null || fail "test_vlan_apply_has_no_5265" "clear failed"

setup_guard
bash "${FO}" apply "${NODE}" "${SRC}" >/dev/null
bash "${FO}" clear >/dev/null
if bash "${FO}" clear >/dev/null; then
  pass "test_clear_twice_is_safe"
else
  fail "test_clear_twice_is_safe" "second clear failed"
fi

setup_guard
bash "${FO}" apply "${NODE}" "${SRC}" >/dev/null
bash "${FO}" force-normal >/dev/null
if ip -4 rule show pref 5265 | grep -q . || ip -4 rule show pref 5199 | grep -q .; then
  fail "test_force_normal_deletes_5265_and_5199" "rule left behind"
elif ! grep -q 'tailscale set --exit-node=$' "${SHIM_LOG}"; then
  fail "test_force_normal_deletes_5265_and_5199" "exit node not cleared"
else
  pass "test_force_normal_deletes_5265_and_5199"
fi

echo "Passed: ${PASS}  Failed: ${FAIL}"
rm -rf "${WORKDIR}"
[[ "${FAIL}" -eq 0 ]]
