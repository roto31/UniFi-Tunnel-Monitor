#!/usr/bin/env bash
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FIX="${ROOT}/tests/fixtures"
# shellcheck disable=SC1091
source "${ROOT}/mac/lib/rule-order.sh"
PASS=0
FAIL=0
pass() { PASS=$((PASS + 1)); printf 'PASS  %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf 'FAIL  %s — %s\n' "$1" "$2"; }

got="$(check_ts_rule_order "${FIX}/ip-rule-ts-ok.txt")" || got="EXIT:$? ${got}"
if [[ "${got}" == "ok" ]]; then
  pass "UDM post-login ip rule PASSES"
else
  fail "UDM post-login ip rule PASSES" "${got}"
fi

got="$(check_ts_rule_order "${FIX}/ip-rule-ts-catchall-low.txt" 2>/dev/null)" && rc=0 || rc=$?
if [[ "${rc}" -ne 0 ]] && printf '%s' "${got}" | grep -q 'catch-all'; then
  pass "catch-all lookup 52 below 5260 FAILS"
else
  fail "catch-all lookup 52 below 5260 FAILS" "rc=${rc} ${got}"
fi

got="$(check_ts_rule_order "${FIX}/ip-rule-ts-noguard.txt" 2>/dev/null)" && rc=0 || rc=$?
if [[ "${rc}" -ne 0 ]] && printf '%s' "${got}" | grep -q 'missing guard'; then
  pass "missing guard FAILS"
else
  fail "missing guard FAILS" "rc=${rc} ${got}"
fi

echo "Passed: ${PASS}  Failed: ${FAIL}"
[[ "${FAIL}" -eq 0 ]]
