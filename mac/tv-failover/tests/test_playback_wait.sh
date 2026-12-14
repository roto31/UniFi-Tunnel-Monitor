#!/usr/bin/env bash
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck disable=SC1091
. "${ROOT}/mac/lib/playback-wait.zsh"
DRILL="${ROOT}/mac/udm-drill.zsh"
PASS=0
FAIL=0
pass() { PASS=$((PASS + 1)); printf 'PASS  %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf 'FAIL  %s — %s\n' "$1" "$2"; }

# Default required length is 5 minutes
unset TVFO_PLAYBACK_SECS
req="$(playback_required_secs)"
if [[ "${req}" -eq 300 ]]; then
  pass "test_playback_default_300s"
else
  fail "test_playback_default_300s" "got=${req}"
fi

export TVFO_PLAYBACK_SECS=12
req="$(playback_required_secs)"
if [[ "${req}" -eq 12 ]]; then
  pass "test_playback_override_secs"
else
  fail "test_playback_override_secs" "got=${req}"
fi

# 60s into a 300s window → 240 left, not ready
left="$(playback_remaining 1000 1060 300)"
if [[ "${left}" -eq 240 ]]; then
  pass "test_playback_remaining_midway"
else
  fail "test_playback_remaining_midway" "left=${left}"
fi
if playback_ready 1000 1060 300; then
  fail "test_playback_not_ready_early" "ready too soon"
else
  pass "test_playback_not_ready_early"
fi

# Exactly at deadline
left="$(playback_remaining 1000 1300 300)"
if [[ "${left}" -eq 0 ]] && playback_ready 1000 1300 300; then
  pass "test_playback_ready_at_deadline"
else
  fail "test_playback_ready_at_deadline" "left=${left}"
fi

# Past deadline clamps to 0
left="$(playback_remaining 1000 2000 300)"
if [[ "${left}" -eq 0 ]]; then
  pass "test_playback_clamps_at_zero"
else
  fail "test_playback_clamps_at_zero" "left=${left}"
fi

fmt="$(playback_fmt 125)"
if [[ "${fmt}" == "2:05" ]]; then
  pass "test_playback_fmt_mmss"
else
  fail "test_playback_fmt_mmss" "fmt=${fmt}"
fi

# Drill wires switch_epoch and wait_playback_on_tailscale
if grep -q 'SWITCH_EPOCH=' "${DRILL}" \
  && grep -q 'wait_playback_on_tailscale' "${DRILL}" \
  && grep -q 'playback_remaining' "${DRILL}" \
  && grep -q 'mode=tailscale' "${DRILL}"; then
  pass "test_drill_enforces_playback_wait"
else
  fail "test_drill_enforces_playback_wait" "helper/switch_epoch not wired"
fi

# Early Enter path removed from video gate (no bare read before wait)
if grep -A20 '^s_home_wan_video()' "${DRILL}" | grep -q 'wait_playback_on_tailscale'; then
  pass "test_home_wan_video_calls_wait"
else
  fail "test_home_wan_video_calls_wait" "s_home_wan_video missing wait"
fi

echo "Passed: ${PASS}  Failed: ${FAIL}"
[[ "${FAIL}" -eq 0 ]]
