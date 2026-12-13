#!/bin/bash
# =============================================================================
# test-site-summary.sh — unit tests for compute_site_summary (raw checks only)
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
MONITOR="${REPO_ROOT}/mac/payload/opt/tunnel-monitor/monitor.sh"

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

if [[ ! -f "${MONITOR}" ]]; then
    echo "ERROR: monitor.sh not found at ${MONITOR}" >&2
    exit 2
fi

printf '%s>> Gate: bash -n monitor.sh%s\n' "${BOLD}${CYAN}" "${RESET}"
bash -n "${MONITOR}"

# Extract compute_site_summary without running the dispatch at the bottom.
# shellcheck disable=SC1090
eval "$(awk '
  /^compute_site_summary\(\)/ { keep=1 }
  keep { print }
  /^}$/ && keep { exit }
' "${MONITOR}")"

expect_summary() {
    local name="$1" our="$2" tunnel="$3" rwan="$4" dns="$5"
    local exp_home="$6" exp_remote="$7" exp_tunnel="$8" exp_headline="$9" exp_subtitle="${10:-}"
    OK_OUR_INTERNET="${our}"
    OK_TUNNEL="${tunnel}"
    OK_REMOTE_WAN="${rwan}"
    OK_DNS_MATCH="${dns}"
    SITE_SUMMARY_HOME=""; SITE_SUMMARY_REMOTE=""; SITE_SUMMARY_TUNNEL=""
    SITE_SUMMARY_HEADLINE=""; SITE_SUMMARY_SUBTITLE=""
    compute_site_summary
    local ok=1
    [[ "${SITE_SUMMARY_HOME}" == "${exp_home}" ]] || ok=0
    [[ "${SITE_SUMMARY_REMOTE}" == "${exp_remote}" ]] || ok=0
    [[ "${SITE_SUMMARY_TUNNEL}" == "${exp_tunnel}" ]] || ok=0
    [[ "${SITE_SUMMARY_HEADLINE}" == "${exp_headline}" ]] || ok=0
    [[ "${SITE_SUMMARY_SUBTITLE}" == "${exp_subtitle}" ]] || ok=0
    if [[ "${ok}" -eq 1 ]]; then
        pass "${name}"
    else
        fail "${name}" "got home=${SITE_SUMMARY_HOME} remote=${SITE_SUMMARY_REMOTE} tunnel=${SITE_SUMMARY_TUNNEL} headline=${SITE_SUMMARY_HEADLINE} subtitle=${SITE_SUMMARY_SUBTITLE}"
    fi
}

printf '%s>> Cases%s\n' "${BOLD}${CYAN}" "${RESET}"
expect_summary "healthy Tunnel UP" true true true true \
    Online Online Up "Tunnel UP" ""
expect_summary "home offline" false false false true \
    Offline Unknown Unknown "Home internet offline" ""
expect_summary "remote offline DNS match" true false false true \
    Online Offline Down "Remote site offline" "power or internet"
expect_summary "VPN down remote online via WAN" true false true true \
    Online Online Down "VPN tunnel down" ""
expect_summary "remote unknown DNS mismatch" true false false false \
    Online Unknown Down "Remote status unknown" ""
expect_summary "remote online via tunnel only" true true false true \
    Online Online Up "Tunnel UP" ""
expect_summary "router unreachable still remote offline from checks" true false false true \
    Online Offline Down "Remote site offline" "power or internet"

summary
