#!/usr/bin/env bash
# Drill argv: help, unknown arg, and missing name all list valid drills.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DRILL="${ROOT}/mac/udm-drill.zsh"
PASS=0
FAIL=0
pass() { PASS=$((PASS + 1)); printf 'PASS  %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf 'FAIL  %s — %s\n' "$1" "$2"; }

help_out="$(zsh "${DRILL}" --help 2>&1)"
rc=$?
if [[ "${rc}" -eq 0 ]] \
  && printf '%s' "${help_out}" | grep -q 'home-wan' \
  && printf '%s' "${help_out}" | grep -q 'exit-node' \
  && printf '%s' "${help_out}" | grep -q 'reboot' \
  && printf '%s' "${help_out}" | grep -q 'vpn-only' \
  && ! printf '%s' "${help_out}" | grep -qi 'alias'; then
  pass "test_drill_help_lists_names"
else
  fail "test_drill_help_lists_names" "rc=${rc} out=${help_out}"
fi

unk_out="$(zsh "${DRILL}" not-a-drill 2>&1)"
rc=$?
if [[ "${rc}" -eq 2 ]] \
  && printf '%s' "${unk_out}" | grep -qi 'Unknown arg' \
  && printf '%s' "${unk_out}" | grep -q 'home-wan' \
  && printf '%s' "${unk_out}" | grep -q 'Valid drills'; then
  pass "test_drill_unknown_lists_names"
else
  fail "test_drill_unknown_lists_names" "rc=${rc} out=${unk_out}"
fi

miss_out="$(zsh "${DRILL}" 2>&1)"
rc=$?
if [[ "${rc}" -eq 2 ]] && printf '%s' "${miss_out}" | grep -q 'Valid drills'; then
  pass "test_drill_missing_name_lists_names"
else
  fail "test_drill_missing_name_lists_names" "rc=${rc} out=${miss_out}"
fi

echo "Passed: ${PASS}  Failed: ${FAIL}"
[[ "${FAIL}" -eq 0 ]]
