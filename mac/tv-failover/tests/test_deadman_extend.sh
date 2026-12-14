#!/usr/bin/env bash
# Dead-man slack helpers + home-wan drill wiring.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck disable=SC1091
. "${ROOT}/mac/lib/deadman-extend.zsh"
DRILL="${ROOT}/mac/udm-drill.zsh"
PASS=0
FAIL=0
pass() { PASS=$((PASS + 1)); printf 'PASS  %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf 'FAIL  %s — %s\n' "$1" "$2"; }

left="$(deadman_secs_left 2000 1000)"
if [[ "${left}" -eq 1000 ]]; then
  pass "test_deadman_secs_left"
else
  fail "test_deadman_secs_left" "left=${left}"
fi

left="$(deadman_secs_left 1000 2000)"
if [[ "${left}" -eq 0 ]]; then
  pass "test_deadman_secs_left_clamps"
else
  fail "test_deadman_secs_left_clamps" "left=${left}"
fi

if deadman_need_extend 719; then
  pass "test_deadman_need_extend_under_12min"
else
  fail "test_deadman_need_extend_under_12min" "719 should extend"
fi

if deadman_need_extend 720; then
  fail "test_deadman_need_extend_at_threshold" "720 should not extend"
else
  pass "test_deadman_need_extend_at_threshold"
fi

if deadman_need_extend 900; then
  fail "test_deadman_need_extend_above" "900 should not extend"
else
  pass "test_deadman_need_extend_above"
fi

mins="$(deadman_extend_minutes)"
if [[ "${mins}" -eq 15 ]]; then
  pass "test_deadman_extend_default_15"
else
  fail "test_deadman_extend_default_15" "mins=${mins}"
fi

mins="$(deadman_extend_minutes 40 30)"
if [[ "${mins}" -eq 30 ]]; then
  pass "test_deadman_extend_cap_30"
else
  fail "test_deadman_extend_cap_30" "mins=${mins}"
fi

if grep -q 'ensure_home_wan_deadline' "${DRILL}" \
  && grep -A5 '^s_home_wan_video()' "${DRILL}" | grep -q 'ensure_home_wan_deadline' \
  && grep -A8 '^s_home_wan_return()' "${DRILL}" | grep -q 'ensure_home_wan_deadline' \
  && grep -q 'return_path=10-ok' "${DRILL}" \
  && grep -q 'return_path=force-normal' "${DRILL}" \
  && grep -A25 '^s_home_wan_return()' "${DRILL}" | grep -q 'return 1'; then
  pass "test_drill_wires_deadline_and_return_path"
else
  fail "test_drill_wires_deadline_and_return_path" "missing ensure/return_path fail"
fi

if grep -q 'deadline_extended' "${DRILL}" \
  && grep -q 'New expiry' "${DRILL}"; then
  pass "test_drill_prints_new_expiry"
else
  fail "test_drill_prints_new_expiry" "missing expiry print/report"
fi

printf '\n%d passed, %d failed\n' "${PASS}" "${FAIL}"
[[ "${FAIL}" -eq 0 ]]
