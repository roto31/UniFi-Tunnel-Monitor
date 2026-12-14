#!/usr/bin/env bash
# Wrapper must survive pkill; unanchored -f 'tailscale up' must not be used.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SHIMS="${ROOT}/tests/shims"
START="${ROOT}/udm/start-tailscale-up.sh"
INSTALL="${ROOT}/mac/udm-install-tailscale.zsh"
EXAMPLE="${ROOT}/config/site.env.example"
PASS=0
FAIL=0
pass() { PASS=$((PASS + 1)); printf 'PASS  %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf 'FAIL  %s — %s\n' "$1" "$2"; }

chmod +x "${SHIMS}"/* "${START}" 2>/dev/null || true
WORKDIR="$(mktemp -d /tmp/tvfo-tsup-test.XXXXXX)"
export PATH="${SHIMS}:${PATH}"
export SHIM_LOG="${WORKDIR}/shim.log"
export TVFO_TS_UP_LOG="${WORKDIR}/up.log"
: > "${SHIM_LOG}"

if grep -qE "TAILSCALE_HOSTNAME=" "${EXAMPLE}"; then
  pass "site.env.example has TAILSCALE_HOSTNAME"
else
  fail "site.env.example has TAILSCALE_HOSTNAME" "missing"
fi
if grep -q 'TAILSCALE_HOSTNAME' "${INSTALL}" && grep -q 'Set TAILSCALE_HOSTNAME' "${INSTALL}"; then
  pass "installer Step 1 fails without TAILSCALE_HOSTNAME"
else
  fail "installer Step 1 fails without TAILSCALE_HOSTNAME" "no check in s_prereq"
fi
if grep -Eq "timeout[[:space:]]+25[[:space:]]+tailscale[[:space:]]+up" "${INSTALL}"; then
  fail "no timeout 25 tailscale up" "still present"
else
  pass "no timeout 25 tailscale up"
fi
if grep -Eq "pkill[[:space:]]+-f[[:space:]]+'tailscale up'" "${INSTALL}"; then
  fail "installer does not unanchored-pkill" "unanchored pkill still in installer"
else
  pass "installer does not unanchored-pkill"
fi

# Unanchored pattern kills a wrapper whose cmdline contains "tailscale up".
un_marker="${WORKDIR}/unanchored"
bash -c "pkill -f 'tailscale up' 2>/dev/null || true; echo survived > '${un_marker}'" || true
sleep 0.2
if [[ -f "${un_marker}" ]]; then
  fail "shim kills wrapper on unanchored pkill" "wrapper survived (shim not matching)"
else
  pass "shim kills wrapper on unanchored pkill"
fi

# Anchored pattern must not kill that wrapper.
an_marker="${WORKDIR}/anchored"
bash -c "pkill -f '^tailscale up' 2>/dev/null || true; echo survived > '${an_marker}'" || true
sleep 0.2
if [[ -f "${an_marker}" ]]; then
  pass "anchored pkill leaves wrapper alive"
else
  fail "anchored pkill leaves wrapper alive" "wrapper was killed"
fi

# Real start script: wrapper must live and must exec tailscale up.
: > "${SHIM_LOG}"
if bash "${START}" --reset --accept-routes=false --accept-dns=false --hostname=test-udm; then
  sleep 0.4
  if grep -q 'tailscale up --reset' "${SHIM_LOG}"; then
    pass "start-tailscale-up.sh runs tailscale up"
  else
    fail "start-tailscale-up.sh runs tailscale up" "shim log: $(cat "${SHIM_LOG}") up.log=$(cat "${TVFO_TS_UP_LOG}" 2>/dev/null)"
  fi
else
  fail "start-tailscale-up.sh runs tailscale up" "script killed or nonzero"
fi

echo "Passed: ${PASS}  Failed: ${FAIL}"
rm -rf "${WORKDIR}"
[[ "${FAIL}" -eq 0 ]]
