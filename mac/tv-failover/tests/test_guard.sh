#!/usr/bin/env bash
# Guard unit tests (PATH shims; no SSH).
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SHIMS="${ROOT}/tests/shims"
GUARD="${ROOT}/udm/guard.sh"
PASS=0
FAIL=0
pass() { PASS=$((PASS + 1)); printf 'PASS  %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf 'FAIL  %s — %s\n' "$1" "$2"; }

chmod +x "${SHIMS}"/* 2>/dev/null || true
WORKDIR="$(mktemp -d /tmp/tvfo-guard-test.XXXXXX)"
export PATH="${SHIMS}:${PATH}"
export SHIM_LOG="${WORKDIR}/shim.log"
export SHIM_IP_RULES="${WORKDIR}/rules"
export TVFO_CONF="${WORKDIR}/site.env"
export TVFO_LOG="${WORKDIR}/failover.log"
cat > "${TVFO_CONF}" <<'EOF'
V30_CIDR="192.0.2.0/24"
V30_IF="br30"
V30_GW="192.0.2.1"
EOF
: > "${SHIM_LOG}"
: > "${SHIM_IP_RULES}"
printf '4|32000:\tfrom all lookup main\n' > "${SHIM_IP_RULES}"

if [[ ! -f "${GUARD}" ]]; then
  fail "guard.sh present" "missing ${GUARD}"
  echo "Passed: ${PASS}  Failed: ${FAIL}"
  exit 1
fi

count_adds() {
  grep -c 'ip -4 rule add' "${SHIM_LOG}" 2>/dev/null || true
  # also -6; caller uses grep
}

bash "${GUARD}" up
bash "${GUARD}" up
adds4="$(grep -cE 'ip -4 rule add' "${SHIM_LOG}" || true)"
adds6="$(grep -cE 'ip -6 rule add' "${SHIM_LOG}" || true)"
if [[ "${adds4}" -eq 3 && "${adds6}" -eq 3 ]]; then
  pass "guard.sh up twice adds each of the six rules once"
else
  fail "guard.sh up twice adds each of the six rules once" "adds4=${adds4} adds6=${adds6} (want 3+3)"
fi

if bash "${GUARD}" check; then
  pass "guard.sh check ok when all six present"
else
  fail "guard.sh check ok when all six present" "check failed"
fi

# Drop IPv4 tailnet exception
tmp="$(mktemp)"
grep -v '|5255:' "${SHIM_IP_RULES}" | grep -v 'to 100.64.0.0/10' > "${tmp}" || true
# more reliably: remove family 4 pref 5255
: > "${tmp}"
while IFS= read -r row; do
  [[ "${row}" == "4|5255:"* ]] && continue
  printf '%s\n' "${row}"
done < "${SHIM_IP_RULES}" > "${tmp}"
mv "${tmp}" "${SHIM_IP_RULES}"
if bash "${GUARD}" check >/dev/null 2>&1; then
  fail "guard.sh check exits 1 when any one is missing" "check succeeded"
else
  pass "guard.sh check exits 1 when any one is missing"
fi

bash "${GUARD}" up >/dev/null
printf '4|32000:\tfrom all lookup main\n' > "${SHIM_IP_RULES}.keep"
# restore decoy by ensuring it exists then down
if ! grep -q 'lookup main' "${SHIM_IP_RULES}"; then
  printf '4|32000:\tfrom all lookup main\n' >> "${SHIM_IP_RULES}"
fi
bash "${GUARD}" down
if grep -q 'lookup main' "${SHIM_IP_RULES}"; then
  leftover="$(grep -v 'lookup main' "${SHIM_IP_RULES}" | grep -v '^$' || true)"
  if [[ -z "${leftover}" ]]; then
    pass "guard.sh down removes all six and leaves other rules"
  else
    fail "guard.sh down removes all six and leaves other rules" "leftover: ${leftover}"
  fi
else
  fail "guard.sh down removes all six and leaves other rules" "decoy 32000 missing"
fi

bash "${GUARD}" up >/dev/null
tpref="$(awk -F'|' '/to 100.64.0.0\/10/ { split($2,a,":"); print a[1]; exit }' "${SHIM_IP_RULES}")"
gpref="$(awk -F'|' '/not from/ { split($2,a,":"); print a[1]; exit }' "${SHIM_IP_RULES}")"
if [[ -n "${tpref}" && -n "${gpref}" && "${tpref}" -lt "${gpref}" ]]; then
  pass "test_guard_keeps_tailnet_reachable (${tpref} < ${gpref})"
else
  fail "test_guard_keeps_tailnet_reachable" "tpref=${tpref} gpref=${gpref}"
fi

echo "Passed: ${PASS}  Failed: ${FAIL}"
rm -rf "${WORKDIR}"
[[ "${FAIL}" -eq 0 ]]
