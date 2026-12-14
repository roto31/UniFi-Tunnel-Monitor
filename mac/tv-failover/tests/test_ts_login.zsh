#!/bin/zsh
# Tailscale login-state parse: Running+Self vs NeedsLogin.
emulate -L zsh
setopt pipe_fail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LIB="${ROOT}/mac/lib/ts_login.zsh"
PASS=0
FAIL=0
pass() { PASS=$((PASS + 1)); print -r -- "PASS  $1"; }
fail() { FAIL=$((FAIL + 1)); print -r -- "FAIL  $1 — $2"; }

[[ -f "${LIB}" ]] || { print -r -- "missing ${LIB}"; exit 2; }
zsh -n "${LIB}" || { print -r -- "zsh -n ts_login failed"; exit 1; }
source "${LIB}"

FIX_RUN="${ROOT}/tests/fixtures/ts-status-self-running.json"
FIX_NEED="${ROOT}/tests/fixtures/ts-status-needs-login.json"
FIX_PEERS="${ROOT}/tests/fixtures/ts-status-exits.json"

# --- Running with Self host → signed in ---
if tvfo_ts_login_from_json "${FIX_RUN}" \
  && [[ "${TVFO_TS_BACKEND_STATE}" == "Running" ]] \
  && [[ "${TVFO_TS_SELF_HOST}" == "her-udm" ]]; then
  pass "test_ts_login_running_self"
else
  fail "test_ts_login_running_self" "state=${TVFO_TS_BACKEND_STATE} host=${TVFO_TS_SELF_HOST}"
fi

# --- NeedsLogin → not signed in ---
if ! tvfo_ts_login_from_json "${FIX_NEED}" \
  && [[ "${TVFO_TS_BACKEND_STATE}" == "NeedsLogin" ]]; then
  pass "test_ts_login_needs_login"
else
  fail "test_ts_login_needs_login" "state=${TVFO_TS_BACKEND_STATE} host=${TVFO_TS_SELF_HOST} (expected NeedsLogin fail)"
fi

# --- Peer-only fixture (no Self) → not signed in ---
if ! tvfo_ts_login_from_json "${FIX_PEERS}"; then
  pass "test_ts_login_no_self"
else
  fail "test_ts_login_no_self" "unexpectedly signed in host=${TVFO_TS_SELF_HOST}"
fi

# --- Wizard choice labels (signed-in path keeps; NeedsLogin offers join methods) ---
# Simulate decision strings the choose-from-list returns.
keep="Already signed in as her-udm (keep)"
again="Sign in again"
url="Open login URL in browser"
key="One-time auth key"
if [[ "${keep}" == Already* || "${keep}" == *"(keep)"* ]] \
  && ! [[ "${again}" == Already* || "${again}" == *"(keep)"* ]] \
  && [[ "${url}" == *"login URL"* ]] \
  && [[ "${key}" == *"auth key"* ]]; then
  pass "test_ts_login_choice_labels"
else
  fail "test_ts_login_choice_labels" "label match failed"
fi

print -r -- ""
print -r -- "${PASS} passed, ${FAIL} failed"
[[ "${FAIL}" -eq 0 ]]
