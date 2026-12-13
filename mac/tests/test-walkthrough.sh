#!/bin/bash
# =============================================================================
# test-walkthrough.sh — non-TTY behavior + apply_config merge
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
LIB="${REPO_ROOT}/scripts/lib/walkthrough.sh"

RED=$'\033[31m'; GREEN=$'\033[32m'; CYAN=$'\033[36m'; BOLD=$'\033[1m'; RESET=$'\033[0m'
RESULTS=()
PASSED=0
FAILED=0

pass() { RESULTS+=("PASS  $1"); PASSED=$((PASSED + 1)); printf '%sPASS%s  %s\n' "${GREEN}" "${RESET}" "$1"; }
fail() { RESULTS+=("FAIL  $1"); FAILED=$((FAILED + 1)); printf '%sFAIL%s  %s — %s\n' "${RED}" "${RESET}" "$1" "$2"; }

summary() {
    printf '\n%sPASS/FAIL SUMMARY%s\n' "${BOLD}${CYAN}" "${RESET}"
    local r
    for r in "${RESULTS[@]}"; do
        if [[ "${r}" == PASS* ]]; then printf '%s%s%s\n' "${GREEN}" "${r}" "${RESET}"
        else printf '%s%s%s\n' "${RED}" "${r}" "${RESET}"; fi
    done
    if [[ "${FAILED}" -eq 0 ]]; then
        printf '%sOVERALL: PASS%s\n' "${BOLD}${GREEN}" "${RESET}"
        return 0
    fi
    printf '%sOVERALL: FAIL%s\n' "${BOLD}${RED}" "${RESET}"
    return 1
}

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    cat <<'EOF'
test-walkthrough.sh — walkthrough lib unit checks

USAGE
    bash mac/tests/test-walkthrough.sh
EOF
    exit 0
fi

printf '%s>> Gate: bash -n walkthrough.sh%s\n' "${BOLD}${CYAN}" "${RESET}"
if bash -n "${LIB}"; then pass "bash -n"; else fail "bash -n" "syntax"; summary; exit 1; fi

# shellcheck source=../../scripts/lib/walkthrough.sh
source "${LIB}"

printf '%s>> Gate: --no-prompt disables%s\n' "${BOLD}${CYAN}" "${RESET}"
if walkthrough_should_prompt --no-prompt; then fail "--no-prompt" "still prompting"; else pass "--no-prompt disables"; fi

printf '%s>> Gate: WALKTHROUGH_NO_PROMPT=1%s\n' "${BOLD}${CYAN}" "${RESET}"
WALKTHROUGH_NO_PROMPT=1
if walkthrough_should_prompt; then fail "env flag" "still prompting"; else pass "env flag disables"; fi
unset WALKTHROUGH_NO_PROMPT

printf '%s>> Gate: apply_config merges placeholders%s\n' "${BOLD}${CYAN}" "${RESET}"
TMP="$(mktemp "${TMPDIR:-/tmp}/wt-config.XXXXXX")"
cat > "${TMP}" <<'EOF'
SMTP_SERVER="REPLACE_WITH_SMTP_SERVER"
SMTP_USER="already-set@example.com"
EOF
walkthrough_reset_pairs
WALKTHROUGH_PAIRS+=("SMTP_SERVER=smtp.mail.me.com")
WALKTHROUGH_PAIRS+=("SMTP_USER=should-not-overwrite@example.com")
walkthrough_apply_config "${TMP}"
if grep -q 'SMTP_SERVER="smtp.mail.me.com"' "${TMP}"; then pass "placeholder replaced"
else fail "placeholder" "SMTP_SERVER not updated"; fi
if grep -q 'SMTP_USER="already-set@example.com"' "${TMP}"; then pass "filled value preserved"
else fail "preserve" "SMTP_USER was overwritten"; fi
if grep -q 'should-not-overwrite' "${TMP}"; then fail "preserve" "overwrite happened"; else pass "no overwrite of filled key"; fi

printf '%s>> Gate: merge missing template keys%s\n' "${BOLD}${CYAN}" "${RESET}"
TMP2="$(mktemp)"
printf 'SMTP_USER="keep@example.com"\n' > "${TMP2}"
TPL="$(mktemp)"
printf 'SMTP_USER="REPLACE_WITH_SMTP_USERNAME"\nSPOKE_MONITOR_ENABLED="false"\nHUB_GATEWAY_LABEL="Hub gateway"\n' > "${TPL}"
# shellcheck disable=SC1091
while IFS= read -r line || [[ -n "${line}" ]]; do
    [[ "${line}" =~ ^[A-Z_][A-Z0-9_]+= ]] || continue
    key="${line%%=*}"
    if ! grep -qE "^${key}=" "${TMP2}"; then
        printf '\n%s\n' "${line}" >> "${TMP2}"
    fi
done < "${TPL}"
if grep -q 'SMTP_USER="keep@example.com"' "${TMP2}"; then pass "merge keeps filled key"
else fail "merge-keep" "filled key changed"; fi
if grep -q 'SPOKE_MONITOR_ENABLED="false"' "${TMP2}"; then pass "merge adds missing key"
else fail "merge-add" "missing key not appended"; fi
rm -f "${TMP2}" "${TPL}"

rm -f "${TMP}"
summary
