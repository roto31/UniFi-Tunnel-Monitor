#!/usr/bin/env bash
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck disable=SC1091
. "${ROOT}/mac/lib/drill-entry.zsh"
DRILL="${ROOT}/mac/udm-drill.zsh"
PASS=0
FAIL=0
pass() { PASS=$((PASS + 1)); printf 'PASS  %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf 'FAIL  %s — %s\n' "$1" "$2"; }

a="$(exit_node_entry_action 'mode=normal exit=- guard=ok')"
if [[ "${a}" == "bootstrap" ]]; then
  pass "test_exit_node_normal_bootstraps"
else
  fail "test_exit_node_normal_bootstraps" "got=${a}"
fi

a="$(exit_node_entry_action 'mode=tailscale exit=203.0.113.10 guard=ok')"
if [[ "${a}" == "continue" ]]; then
  pass "test_exit_node_tailscale_continues"
else
  fail "test_exit_node_tailscale_continues" "got=${a}"
fi

a="$(exit_node_entry_action 'mode=weird')"
rc=$?
if [[ "${a}" == "fail" && "${rc}" -ne 0 ]]; then
  pass "test_exit_node_bad_status_fails"
else
  fail "test_exit_node_bad_status_fails" "got=${a} rc=${rc}"
fi

if exit_node_has_primary 'mode=tailscale exit=203.0.113.10 guard=ok' '203.0.113.10'; then
  pass "test_exit_node_has_primary"
else
  fail "test_exit_node_has_primary" "primary not detected"
fi

if exit_node_has_primary 'mode=tailscale exit=203.0.113.11 guard=ok' '203.0.113.10'; then
  fail "test_exit_node_rejects_secondary_as_primary" "matched wrong exit"
else
  pass "test_exit_node_rejects_secondary_as_primary"
fi

# Drill no longer hard-fails with "Not in failover"
if grep -q 'Not in failover' "${DRILL}"; then
  fail "test_exit_node_drill_no_hard_fail" "old error string still present"
else
  pass "test_exit_node_drill_no_hard_fail"
fi

if grep -A40 '^s_ex_ssh()' "${DRILL}" | grep -q 'bootstrap' \
  && grep -A40 '^s_ex_ssh()' "${DRILL}" | grep -q 'drill-set --vpn-down --home-wan-down' \
  && grep -A40 '^s_ex_ssh()' "${DRILL}" | grep -q "wait_status 'mode=tailscale'" \
  && grep -A40 '^s_ex_ssh()' "${DRILL}" | grep -q 'exit_node_has_primary'; then
  pass "test_exit_node_ssh_bootstraps_outage"
else
  fail "test_exit_node_ssh_bootstraps_outage" "s_ex_ssh missing bootstrap path"
fi

if grep -A15 '^s_ex_arm()' "${DRILL}" | grep -q 'NEED_DEADMAN'; then
  pass "test_exit_node_arm_skips_if_already_armed"
else
  fail "test_exit_node_arm_skips_if_already_armed" "s_ex_arm should check NEED_DEADMAN"
fi

echo "Passed: ${PASS}  Failed: ${FAIL}"
[[ "${FAIL}" -eq 0 ]]
