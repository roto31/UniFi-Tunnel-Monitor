#!/usr/bin/env bash
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck disable=SC1091
. "${ROOT}/mac/lib/route-test-helpers.zsh"
RT="${ROOT}/mac/udm-route-test.zsh"
PASS=0
FAIL=0
pass() { PASS=$((PASS + 1)); printf 'PASS  %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf 'FAIL  %s — %s\n' "$1" "$2"; }

out="$(dns_baseline_verdict 0)"
rc=$?
if [[ "${rc}" -eq 0 && "${out}" == "ok" ]]; then
  pass "test_dns_baseline_ok_continues"
else
  fail "test_dns_baseline_ok_continues" "rc=${rc} out=${out}"
fi

out="$(dns_baseline_verdict 1)"
rc=$?
if [[ "${rc}" -eq 1 && "${out}" == *"DNS is broken already"* ]]; then
  pass "test_dns_baseline_fail_stops_before_apply"
else
  fail "test_dns_baseline_fail_stops_before_apply" "rc=${rc} out=${out}"
fi

out="$(dns_after_verdict 0 0)"
rc=$?
if [[ "${rc}" -eq 0 && "${out}" == "ok" ]]; then
  pass "test_dns_after_ok_when_baseline_ok"
else
  fail "test_dns_after_ok_when_baseline_ok" "rc=${rc} out=${out}"
fi

out="$(dns_after_verdict 0 1)"
rc=$?
if [[ "${rc}" -eq 1 && "${out}" == *"failed after"* ]]; then
  pass "test_dns_after_fail_only_if_baseline_passed"
else
  fail "test_dns_after_fail_only_if_baseline_passed" "rc=${rc} out=${out}"
fi

out="$(dns_after_verdict 1 1)"
rc=$?
if [[ "${rc}" -eq 0 ]]; then
  pass "test_dns_after_skips_when_baseline_already_failed"
else
  fail "test_dns_after_skips_when_baseline_already_failed" "rc=${rc} out=${out}"
fi

if grep -q 'dig @127.0.0.1 example.com +time=3 +tries=1 +short' "${RT}" \
  && ! grep -q 'dig @\${dns} example.com -b' "${RT}" \
  && ! grep -q 'dig @.* -b \${V30_GW}' "${RT}"; then
  pass "test_route_test_uses_loopback_dig_not_bind_gw"
else
  fail "test_route_test_uses_loopback_dig_not_bind_gw" "still uses -b V30_GW or missing loopback dig"
fi

if grep -q 'dns_baseline_verdict' "${RT}" && grep -q 'dns_after_verdict' "${RT}"; then
  pass "test_route_test_wires_dns_verdicts"
else
  fail "test_route_test_wires_dns_verdicts" "helpers not called"
fi

if grep -A20 '^undo_apply()' "${RT}" | grep -q 'cancel_deadman' \
  && grep -q "${DEADMAN_STOP_CMD}" "${RT}"; then
  pass "test_failure_path_cancels_deadman"
else
  fail "test_failure_path_cancels_deadman" "undo_apply missing cancel_deadman or stop cmd"
fi

if grep -q 'Failure path — stopping tv-failover-deadman' "${RT}" \
  && grep -q 'deadman_cancelled=1' "${RT}"; then
  pass "test_failure_path_reports_deadman_cancel"
else
  fail "test_failure_path_reports_deadman_cancel" "missing report/message"
fi

echo "Passed: ${PASS}  Failed: ${FAIL}"
[[ "${FAIL}" -eq 0 ]]
