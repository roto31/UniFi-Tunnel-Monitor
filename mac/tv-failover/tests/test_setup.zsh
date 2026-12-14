#!/bin/zsh
# Task 6 setup wizard tests (TVFO_NO_GUI=1, remote/install skipped).
emulate -L zsh
setopt pipe_fail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SETUP="${ROOT}/mac/tv-failover-setup.zsh"
PASS=0
FAIL=0
pass() { PASS=$((PASS + 1)); print -r -- "PASS  $1"; }
fail() { FAIL=$((FAIL + 1)); print -r -- "FAIL  $1 — $2"; }

[[ -f "${SETUP}" ]] || { print -r -- "missing ${SETUP}"; exit 2; }
zsh -n "${SETUP}" || { print -r -- "zsh -n setup failed"; exit 1; }
zsh -n "${ROOT}/mac/lib/dialogs.zsh" || { print -r -- "zsh -n dialogs failed"; exit 1; }

# Feed answers for a full SKIP_REMOTE write (welcome y through write y; install n)
# Order matches ask_* prompts in skip-remote path.
answers_write() {
  cat <<'EOF'
y
192.0.2.10
30
home.example.com
198.51.100.50
203.0.113.1 203.0.113.2
Primary|Secondary
gw-hostname
n
192.0.2.20
192.0.2.21
n
y
n
EOF
}

run_setup() {
  local conf="$1"
  shift
  TVFO_NO_GUI=1 TVFO_SETUP_SKIP_REMOTE=1 TVFO_SETUP_SKIP_INSTALL=1 \
    "$@" zsh "${SETUP}" --config "${conf}"
}

# --- test_writes_all_keys ---
WORKDIR="$(mktemp -d /tmp/tvfo-setup.XXXXXX)"
CONF="${WORKDIR}/site.env"
REPORT_DIR="${WORKDIR}/Downloads"
mkdir -p "${REPORT_DIR}"
HOME="${WORKDIR}" answers_write | run_setup "${CONF}" >/dev/null 2>&1
need=(UDM TV_VLAN_ID HOME_DDNS HOME_WAN_IP EXIT_NODES TAILSCALE_HOSTNAME TEST_TV_IP OTHER_TV_IP INTERVAL)
missing=0
for k in "${need[@]}"; do
  grep -q "^${k}=" "${CONF}" 2>/dev/null || missing=1
done
if [[ -f "${CONF}" && "${missing}" -eq 0 ]] && grep -q 'UDM="192.0.2.10"' "${CONF}"; then
  pass "test_writes_all_keys"
else
  fail "test_writes_all_keys" "conf=$(cat "${CONF}" 2>/dev/null | head -20)"
fi

# --- test_reconfigure_keeps_existing ---
print -r -- 'SPECIAL="keep-me"' >> "${CONF}"
chmod 600 "${CONF}"
HOME="${WORKDIR}" answers_write | run_setup "${CONF}" --reconfigure >/dev/null 2>&1
if grep -q 'SPECIAL="keep-me"' "${CONF}"; then
  pass "test_reconfigure_keeps_existing"
else
  fail "test_reconfigure_keeps_existing" "$(grep SPECIAL "${CONF}" 2>/dev/null || echo none)"
fi

# --- test_cancel_writes_nothing ---
CONF2="${WORKDIR}/never.env"
# Answer n to welcome
print -r -- 'n' | HOME="${WORKDIR}" TVFO_NO_GUI=1 TVFO_SETUP_SKIP_REMOTE=1 TVFO_SETUP_SKIP_INSTALL=1 \
  zsh "${SETUP}" --config "${CONF2}" >/dev/null 2>&1 || true
if [[ ! -f "${CONF2}" ]]; then
  pass "test_cancel_writes_nothing"
else
  fail "test_cancel_writes_nothing" "file was created"
fi

# --- test_interval_below_30_rejected ---
CONF3="${WORKDIR}/bad-interval.env"
# Same as write answers but say y to advanced and interval 10
{
  print -r -- y
  print -r -- 192.0.2.10
  print -r -- 30
  print -r -- home.example.com
  print -r -- 198.51.100.50
  print -r -- '203.0.113.1'
  print -r -- Primary
  print -r -- gw-hostname
  print -r -- n
  print -r -- 192.0.2.20
  print -r -- 192.0.2.21
  print -r -- y
  print -r -- 10
  print -r -- 4
  print -r -- 10
} | HOME="${WORKDIR}" TVFO_NO_GUI=1 TVFO_SETUP_SKIP_REMOTE=1 TVFO_SETUP_SKIP_INSTALL=1 \
  zsh "${SETUP}" --config "${CONF3}" >/dev/null 2>&1
rc=$?
if [[ "${rc}" -ne 0 ]] && { [[ ! -f "${CONF3}" ]] || ! grep -q 'INTERVAL="10"' "${CONF3}" 2>/dev/null; }; then
  pass "test_interval_below_30_rejected"
else
  fail "test_interval_below_30_rejected" "rc=${rc} conf=$(cat "${CONF3}" 2>/dev/null | grep INTERVAL || true)"
fi

# --- test_auth_key_never_written ---
CONF4="${WORKDIR}/auth.env"
LOGDIR="${WORKDIR}/logs"
mkdir -p "${LOGDIR}"
{
  print -r -- y
  print -r -- 192.0.2.10
  print -r -- 30
  print -r -- home.example.com
  print -r -- 198.51.100.50
  print -r -- '203.0.113.1'
  print -r -- Primary
  print -r -- gw-hostname
  print -r -- y
  print -r -- 'tskey-auth-TEST'
  print -r -- 192.0.2.20
  print -r -- 192.0.2.21
  print -r -- n
  print -r -- y
  print -r -- n
} | HOME="${WORKDIR}" TVFO_NO_GUI=1 TVFO_SETUP_SKIP_REMOTE=1 TVFO_SETUP_SKIP_INSTALL=1 \
  zsh "${SETUP}" --config "${CONF4}" >"${LOGDIR}/out.txt" 2>"${LOGDIR}/err.txt"
hit=0
grep -R -n 'tskey-auth-TEST' "${CONF4}" "${LOGDIR}" "${WORKDIR}/Downloads" 2>/dev/null | grep -q . && hit=1
if [[ "${hit}" -eq 0 ]]; then
  pass "test_auth_key_never_written"
else
  fail "test_auth_key_never_written" "$(grep -R 'tskey-auth-TEST' "${CONF4}" "${LOGDIR}" "${WORKDIR}/Downloads" 2>/dev/null | head -5)"
fi

# --- test_no_email_script_means_log_only ---
if [[ -f "${CONF}" ]] && grep -ql 'log only' "${WORKDIR}/Downloads"/tv-failover-setup-*.txt 2>/dev/null; then
  pass "test_no_email_script_means_log_only"
elif grep -R -l 'log only' "${WORKDIR}/Downloads" 2>/dev/null | head -1 | grep -q .; then
  pass "test_no_email_script_means_log_only"
else
  # Fallback: DONE path mentions log only in report from first run
  if grep -R 'email_mode=log only\|log only' "${WORKDIR}" 2>/dev/null | grep -q .; then
    pass "test_no_email_script_means_log_only"
  else
    fail "test_no_email_script_means_log_only" "no log-only note in report"
  fi
fi

print -r -- ""
print -r -- "${PASS} passed, ${FAIL} failed"
[[ "${FAIL}" -eq 0 ]]
