#!/usr/bin/env bash
# Parser unit tests for mac/udm-survey.zsh (no SSH).
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SURVEY="${ROOT}/mac/udm-survey.zsh"
FIX="${ROOT}/tests/fixtures"
PASS=0
FAIL=0

pass() { PASS=$((PASS + 1)); printf 'PASS  %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf 'FAIL  %s — %s\n' "$1" "$2"; }

if [[ ! -f "${SURVEY}" ]]; then
  echo "FAIL  missing ${SURVEY}"
  exit 1
fi

# shellcheck disable=SC1090
SURVEY_LIB_ONLY=1 source "${SURVEY}"

expect_eq() {
  local name="$1" got="$2" want="$3"
  if [[ "${got}" == "${want}" ]]; then pass "${name}"; else fail "${name}" "got '${got}' want '${want}'"; fi
}

expect_fail() {
  local name="$1"
  shift
  if "$@" >/dev/null 2>&1; then fail "${name}" "expected non-zero"; else pass "${name}"; fi
}

got="$(parse_tv_vlan "${FIX}/ip-o-addr.txt")" || got="EXIT:$?"
expect_eq "parse_tv_vlan br30 at 192.0.2.1/24" "${got}" "br30 192.0.2.0/24 192.0.2.1"

got="$(parse_vlan_dns "${FIX}/dnsmasq-opt6.txt" "192.0.2.1")" || got="EXIT:$?"
expect_eq "parse_vlan_dns option 6" "${got}" "192.0.2.1"

got="$(parse_vlan_dns "${FIX}/dnsmasq-no-opt6.txt" "192.0.2.1")" || got="EXIT:$?"
expect_eq "parse_vlan_dns fallback gateway" "${got}" "192.0.2.1"

expect_fail "parse_vlan_dns undetermined" parse_vlan_dns "${FIX}/dnsmasq-no-opt6.txt" ""

if tm_has_writes "${FIX}/tm-readonly.txt"; then
  fail "tm_has_writes readonly" "expected no writes"
else
  pass "tm_has_writes readonly"
fi
if tm_has_writes "${FIX}/tm-write.txt"; then
  pass "tm_has_writes detects ip rule add / iptables -A / tailscale"
else
  fail "tm_has_writes write fixture" "expected match"
fi

got="$(parse_tv_vlan "${FIX}/ip-o-addr.txt")" || got="EXIT:$?"
if [[ "${got}" == *br10* ]]; then
  fail "parse_tv_vlan ignores .30. on other bridges" "matched br10: ${got}"
else
  pass "parse_tv_vlan ignores .30. on other bridges"
fi

got="$(parse_vpn_if "${FIX}/ip-o-addr.txt" "198.51.100.2")" || got="EXIT:$?"
expect_eq "parse_vpn_if tun1" "${got}" "tun1"

got="$(parse_tv_pref "${FIX}/ip-rule.txt" "${FIX}/ip-route-all.txt" "tun1")" || got="EXIT:$?"
expect_eq "parse_tv_pref min(32503,5200)-1" "${got}" "5199"

got="$(parse_tv_pref "${FIX}/ip-rule-low.txt" "${FIX}/ip-route-all.txt" "tun1")" || got="EXIT:$?"
expect_eq "parse_tv_pref 4000-1" "${got}" "3999"

expect_fail "parse_tv_vlan missing br30" parse_tv_vlan "${FIX}/ip-o-addr-nobr30.txt"

got="$(TV_VLAN_ID=40 parse_tv_vlan "${FIX}/ip-o-addr-vlan40.txt")" || got="EXIT:$?"
expect_eq "parse_tv_vlan br40" "${got}" "br40 192.0.2.0/24 192.0.2.41"

got="$(parse_tunnel_peer "${FIX}/ip-o-addr.txt" "tun1")" || got="EXIT:$?"
expect_eq "parse_tunnel_peer" "${got}" "198.51.100.1"

got="$(check_compat "UniFi Dream Machine" "6.0.19" 1 2>&1)" || got="EXIT:$?"
expect_eq "check_compat UDM 6.0.19" "$(printf '%s\n' "${got}" | grep -v '^notice:')" "ok"

out="$(check_compat "UniFi Dream Machine" "1.12.38" 1 2>&1)" || true
if printf '%s\n' "${out}" | grep -q 'unsupported: UniFi OS 1.x'; then
  pass "check_compat UniFi OS 1.x"
else
  fail "check_compat UniFi OS 1.x" "${out}"
fi

out="$(check_compat "UniFi Network Video Recorder" "4.0.5" 0 2>&1)" || true
if printf '%s\n' "${out}" | grep -q 'unsupported: userspace-only device (NVR/NAS)'; then
  pass "check_compat NVR"
else
  fail "check_compat NVR" "${out}"
fi

out="$(check_compat "UniFi Security Gateway" "" 0 2>&1)" || true
if printf '%s\n' "${out}" | grep -q 'unsupported: USG'; then
  pass "check_compat USG"
else
  fail "check_compat USG" "${out}"
fi

out="$(check_compat "UniFi Cloud Gateway Max" "4.1.0" 1 2>&1)" || rc=$?
rc="${rc:-0}"
if printf '%s\n' "${out}" | grep -qx 'ok' || printf '%s\n' "${out}" | grep -q '^ok$'; then
  if printf '%s\n' "${out}" | grep -q 'notice:.*TS_TUN_DISABLE_TCP_GRO=1'; then
    pass "check_compat Cloud Gateway notice"
  else
    fail "check_compat Cloud Gateway notice" "ok but missing GRO notice: ${out}"
  fi
else
  fail "check_compat Cloud Gateway Max" "rc=${rc} ${out}"
fi

echo "Passed: ${PASS}  Failed: ${FAIL}"
[[ "${FAIL}" -eq 0 ]]
