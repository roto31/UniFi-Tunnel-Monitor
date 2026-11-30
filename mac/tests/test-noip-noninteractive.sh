#!/bin/bash
# =============================================================================
# test-noip-noninteractive.sh — stdin parsing / validation for noip-mac.zsh
# Does NOT call live UniFi or No-IP APIs (stubs tools gate via HOME isolation).
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
NOIP="${REPO_ROOT}/mac/noip-updater/noip-mac.zsh"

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
    printf '%sPassed: %s  Failed: %s%s\n' "${CYAN}" "${PASSED}" "${FAILED}" "${RESET}"
    if [[ "${FAILED}" -eq 0 ]]; then
        printf '%sOVERALL: PASS%s\n' "${BOLD}${GREEN}" "${RESET}"
        return 0
    fi
    printf '%sOVERALL: FAIL%s\n' "${BOLD}${RED}" "${RESET}"
    return 1
}

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    cat <<'EOF'
test-noip-noninteractive.sh — No-IP non-interactive stdin gates

USAGE
    bash mac/tests/test-noip-noninteractive.sh
EOF
    exit 0
fi

printf '%s>> Gate: zsh -n noip-mac.zsh%s\n' "${BOLD}${CYAN}" "${RESET}"
if zsh -n "${NOIP}" 2>/dev/null; then pass "zsh -n"; else fail "zsh -n" "syntax error"; summary; exit 1; fi

printf '%s>> Gate: --help%s\n' "${BOLD}${CYAN}" "${RESET}"
if zsh "${NOIP}" --help 2>&1 | grep -q 'NON-INTERACTIVE'; then pass "--help mentions stdin keys"
else fail "--help" "missing NON-INTERACTIVE section"; fi

printf '%s>> Gate: blank stdin rejected%s\n' "${BOLD}${CYAN}" "${RESET}"
TMPHOME="$(mktemp -d "${TMPDIR:-/tmp}/noip-test.XXXXXX")"
export HOME="${TMPHOME}"
OUT="$(printf '' | zsh "${NOIP}" install --non-interactive 2>&1 || true)"
if printf '%s' "${OUT}" | grep -qiE 'FAIL|blank|ERROR'; then pass "blank stdin fails"
else fail "blank stdin" "expected failure, got: ${OUT:0:200}"; fi
if printf '%s' "${OUT}" | grep -qiE 'sk-|password|secret'; then
    fail "blank stdin leak" "output looked secret-like"
else
    pass "blank stdin does not echo secrets"
fi

printf '%s>> Gate: missing EMAIL rejected%s\n' "${BOLD}${CYAN}" "${RESET}"
OUT="$(printf 'HOST=example.ddns.net\nCONSOLE=FarConsole\nAPI_KEY=abc\nUSER=u\nPASS=p\n' | zsh "${NOIP}" install --non-interactive 2>&1 || true)"
if printf '%s' "${OUT}" | grep -qiE 'FAIL|blank'; then pass "incomplete keys fail"
else fail "incomplete keys" "expected failure"; fi
if printf '%s' "${OUT}" | grep -F 'abc' >/dev/null; then
    fail "incomplete leak" "API_KEY value appeared in output"
else
    pass "incomplete run does not echo API_KEY"
fi

printf '%s>> Gate: unknown key rejected%s\n' "${BOLD}${CYAN}" "${RESET}"
OUT="$(printf 'HOST=example.ddns.net\nCONSOLE=FarConsole\nAPI_KEY=abc\nUSER=u\nPASS=p\nEMAIL=a@b.co\nEVIL=1\n' | zsh "${NOIP}" install --non-interactive 2>&1 || true)"
if printf '%s' "${OUT}" | grep -qi 'Unknown stdin key'; then pass "unknown key rejected"
else fail "unknown key" "expected Unknown stdin key"; fi

rm -rf "${TMPHOME}"
summary
