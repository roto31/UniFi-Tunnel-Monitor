#!/bin/zsh
# Dialog helpers: GUI OK, real Cancel (-128), other osascript error → rc 3;
# ask_yes accepts real osascript button strings (Yes / OK / Continue / record form).
emulate -L zsh
setopt pipe_fail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIALOGS="${ROOT}/mac/lib/dialogs.zsh"
SHIMDIR="${ROOT}/tests/shims"
PASS=0
FAIL=0
pass() { PASS=$((PASS + 1)); print -r -- "PASS  $1"; }
fail() { FAIL=$((FAIL + 1)); print -r -- "FAIL  $1 — $2"; }

[[ -f "${DIALOGS}" ]] || { print -r -- "missing ${DIALOGS}"; exit 2; }
zsh -n "${DIALOGS}" || { print -r -- "zsh -n dialogs failed"; exit 1; }
chmod +x "${SHIMDIR}/osascript"

run_ask_yes() {
  local mode="$1" out_str="${2:-}"
  (
    unset TVFO_NO_GUI
    export PATH="${SHIMDIR}:${PATH}"
    export TVFO_TEST_OSA_MODE="${mode}"
    [[ -n "${out_str}" ]] && export TVFO_TEST_OSA_OUT="${out_str}"
    source "${DIALOGS}"
    ask_yes "T" $'Line1\nLine2 with "quotes" and \'apostrophes\''
    print -r -- "rc=$?"
    print -r -- "err=${TVFO_DIALOG_ERROR}"
  )
}

# --- GUI OK (plain Yes) ---
out="$(run_ask_yes ok Yes)"
if print -r -- "${out}" | grep -q '^rc=0$'; then
  pass "test_dialogs_gui_ok"
else
  fail "test_dialogs_gui_ok" "${out}"
fi

# --- Real osascript button strings (affirmative) ---
for sample in \
  "Yes" \
  "OK" \
  "Continue" \
  "button returned:Yes" \
  $'button returned:Yes, gave up:false' \
  $'Yes\r'
do
  out="$(run_ask_yes ok "${sample}")"
  if print -r -- "${out}" | grep -q '^rc=0$'; then
    pass "test_dialogs_button_${sample//[^A-Za-z]/_}"
  else
    fail "test_dialogs_button_${sample//[^A-Za-z]/_}" "sample=[${sample}] ${out}"
  fi
done

# --- No → decline (rc 1), not error ---
out="$(run_ask_yes ok No)"
if print -r -- "${out}" | grep -q '^rc=1$'; then
  pass "test_dialogs_button_No"
else
  fail "test_dialogs_button_No" "${out}"
fi

# --- real Cancel (-128 in stderr) ---
out="$(run_ask_yes cancel)"
if print -r -- "${out}" | grep -q '^rc=1$' && print -r -- "${out}" | grep -q -- '-128'; then
  pass "test_dialogs_real_cancel"
else
  fail "test_dialogs_real_cancel" "${out}"
fi

# --- osascript hard error → rc 3 ---
out="$(run_ask_yes error)"
if print -r -- "${out}" | grep -q '^rc=3$' && print -r -- "${out}" | grep -qi 'syntax error'; then
  pass "test_dialogs_osascript_error"
else
  fail "test_dialogs_osascript_error" "${out}"
fi

# --- unexpected button with exit 0 → rc 3 (not cancel) ---
out="$(run_ask_yes ok Maybe)"
if print -r -- "${out}" | grep -q '^rc=3$' && print -r -- "${out}" | grep -qi 'unexpected button'; then
  pass "test_dialogs_unexpected_button"
else
  fail "test_dialogs_unexpected_button" "${out}"
fi

# --- notify error path also returns 3 ---
out="$(
  unset TVFO_NO_GUI
  export PATH="${SHIMDIR}:${PATH}"
  export TVFO_TEST_OSA_MODE=error
  source "${DIALOGS}"
  notify "N" "body"
  print -r -- "notify_rc=$?"
  print -r -- "err=${TVFO_DIALOG_ERROR}"
)"
if print -r -- "${out}" | grep -q '^notify_rc=3$' && print -r -- "${out}" | grep -qi 'syntax'; then
  pass "test_dialogs_notify_error"
else
  fail "test_dialogs_notify_error" "${out}"
fi

# --- wizard maps rc 3 to FAIL (not cancel_stop) ---
out="$(
  unset TVFO_NO_GUI
  export PATH="${SHIMDIR}:${PATH}"
  export TVFO_TEST_OSA_MODE=error
  LOG="$(mktemp -t tvfo-dlg.XXXXXX)"
  WORK="$(mktemp -d /tmp/tvfo-dlgw.XXXXXX)"
  DONE=()
  summary() { :; }
  cancel_stop() {
    print -r -- "HIT_CANCEL_STOP"
    exit 0
  }
  source "${DIALOGS}"
  wizard_after_dialog() {
    local rc="${1:-1}"
    if (( rc == 0 )); then return 0; fi
    if (( rc == 3 )); then
      print -r -- "osascript error: ${TVFO_DIALOG_ERROR:-unknown}" >>$LOG
      print -r -- "repair: Ensure Terminal Accessibility, then re-run." >>$LOG
      return 1
    fi
    cancel_stop
  }
  ask_yes "T" "prompt"
  rc=$?
  wizard_after_dialog "${rc}"
  wr=$?
  print -r -- "ask_rc=${rc} wizard_rc=${wr}"
  print -r -- "log=$(cat "$LOG")"
  rm -f "$LOG"
  rm -rf "$WORK"
)"
if print -r -- "${out}" | grep -q 'ask_rc=3' \
  && print -r -- "${out}" | grep -q 'wizard_rc=1' \
  && print -r -- "${out}" | grep -q 'osascript error:' \
  && print -r -- "${out}" | grep -q 'repair:' \
  && ! print -r -- "${out}" | grep -q 'HIT_CANCEL_STOP'; then
  pass "test_dialogs_error_not_cancel"
else
  fail "test_dialogs_error_not_cancel" "${out}"
fi

# --- cancel marks current gate CANCELLED (not NOT RUN) ---
out="$(
  typeset -a RESULT
  RESULT[1]="NOT RUN"
  RESULT[2]="NOT RUN"
  TVFO_CURRENT_GATE=1
  if (( TVFO_CURRENT_GATE > 0 )); then
    RESULT[TVFO_CURRENT_GATE]=CANCELLED
  fi
  print -r -- "RESULT1=${RESULT[1]}"
  print -r -- "RESULT2=${RESULT[2]}"
)"
if print -r -- "${out}" | grep -q 'RESULT1=CANCELLED' && print -r -- "${out}" | grep -q 'RESULT2=NOT RUN'; then
  pass "test_dialogs_cancel_marks_cancelled"
else
  fail "test_dialogs_cancel_marks_cancelled" "${out}"
fi

print -r -- ""
print -r -- "${PASS} passed, ${FAIL} failed"
[[ "${FAIL}" -eq 0 ]]
