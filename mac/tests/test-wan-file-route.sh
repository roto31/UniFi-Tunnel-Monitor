#!/bin/bash
# =============================================================================
# test-wan-file-route.sh — unit tests for apply_wan_file + check_target_route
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

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    cat <<'EOF'
test-wan-file-route.sh — apply_wan_file / check_target_route unit tests

USAGE
    bash mac/tests/test-wan-file-route.sh
EOF
    exit 0
fi

if [[ ! -f "${MONITOR}" ]]; then
    echo "ERROR: monitor.sh not found at ${MONITOR}" >&2
    exit 2
fi

printf '%s>> Gate: bash -n monitor.sh%s\n' "${BOLD}${CYAN}" "${RESET}"
if /bin/bash -n "${MONITOR}"; then pass "bash -n monitor.sh"
else fail "bash -n monitor.sh" "syntax error"; summary; exit 1; fi

TMP="$(mktemp -d "${TMPDIR:-/tmp}/tm-wan-route.XXXXXX")"
cleanup() { rm -rf "${TMP}"; }
trap cleanup EXIT

awk '
    /^apply_wan_file\(\)/ {keep=1}
    /^check_target_route\(\)/ {keep=1}
    keep {print}
    /^}$/ && keep {keep=0; print ""}
' "${MONITOR}" > "${TMP}/helpers.sh"

log_warn() { :; }
cat > "${TMP}/notify.sh" <<'EOF'
#!/bin/bash
echo "NOTIFY:$*" >> "$(dirname "$0")/notify.log"
EOF
chmod +x "${TMP}/notify.sh"

test_apply() {
    local name="$1" want="$2" setup="$3"
    if (
        # shellcheck disable=SC1090
        source "${TMP}/helpers.sh"
        REMOTE_WAN_IP="198.51.100.1"
        REMOTE_WAN_IP_FILE=""
        REMOTE_WAN_IP_MAX_MIN=15
        SCRIPT_DIR="${TMP}"
        eval "${setup}"
        apply_wan_file
        [[ "${REMOTE_WAN_IP}" == "${want}" ]]
    ); then pass "${name}"; else fail "${name}" "unexpected REMOTE_WAN_IP"; fi
}

printf '\n%s>> Gate: apply_wan_file%s\n' "${BOLD}${CYAN}" "${RESET}"

test_apply "valid public IP used" "203.0.113.77" \
    'REMOTE_WAN_IP_FILE="'"${TMP}"'/wan-good"; printf "203.0.113.77\n" > "'"${TMP}"'/wan-good"'

test_apply "junk falls back" "198.51.100.1" \
    'REMOTE_WAN_IP_FILE="'"${TMP}"'/wan-junk"; printf "not-an-ip\n" > "'"${TMP}"'/wan-junk"'

test_apply "private falls back" "198.51.100.1" \
    'REMOTE_WAN_IP_FILE="'"${TMP}"'/wan-priv"; printf "10.255.255.1\n" > "'"${TMP}"'/wan-priv"'

test_apply "CGNAT falls back" "198.51.100.1" \
    'REMOTE_WAN_IP_FILE="'"${TMP}"'/wan-cgnat"; printf "100.64.1.2\n" > "'"${TMP}"'/wan-cgnat"'

test_apply "missing falls back" "198.51.100.1" \
    'REMOTE_WAN_IP_FILE="'"${TMP}"'/does-not-exist"'

test_apply "symlink falls back" "198.51.100.1" \
    'printf "203.0.113.88\n" > "'"${TMP}"'/wan-real"; ln -sf "'"${TMP}"'/wan-real" "'"${TMP}"'/wan-link"; REMOTE_WAN_IP_FILE="'"${TMP}"'/wan-link"'

printf '203.0.113.99\n' > "${TMP}/wan-old"
touch -t 202001010000 "${TMP}/wan-old"
test_apply "older than max age falls back" "198.51.100.1" \
    'REMOTE_WAN_IP_FILE="'"${TMP}"'/wan-old"; REMOTE_WAN_IP_MAX_MIN=15'

test_apply "unset file leaves REMOTE_WAN_IP" "198.51.100.1" \
    'REMOTE_WAN_IP_FILE=""'

printf '\n%s>> Gate: check_target_route%s\n' "${BOLD}${CYAN}" "${RESET}"

cat > "${TMP}/route" <<'EOF'
#!/bin/bash
if [[ "$*" == *get* ]]; then
  echo "   interface: ipsec0"
fi
EOF
chmod +x "${TMP}/route"

test_route_advisory() {
    local name="$1" expect_adv="$2" tunnel_ok="$3" expect_flag="$4"
    if (
        PATH="${TMP}:${PATH}"
        # shellcheck disable=SC1090
        source "${TMP}/helpers.sh"
        SCRIPT_DIR="${TMP}/rt-${RANDOM}"
        mkdir -p "${SCRIPT_DIR}"
        NOTIFY_BIN="${TMP}/notify.sh"
        NOTIFY_SOUND_DOWN="Glass"
        OK_TUNNEL="${tunnel_ok}"
        REMOTE_LAN_IP="192.0.2.1"
        ADVISORIES=""
        append_advisory() {
            if [[ -z "${ADVISORIES}" ]]; then
                ADVISORIES="$1"
            else
                ADVISORIES="${ADVISORIES}
$1"
            fi
        }
        DIAGNOSIS="TUNNEL_DOWN"
        check_target_route
        local has=0
        [[ "${ADVISORIES}" == *TARGET_ROUTED_VIA_VPN* ]] && has=1
        [[ "${has}" -eq "${expect_adv}" ]] || exit 1
        [[ "${DIAGNOSIS}" == "TUNNEL_DOWN" ]] || exit 1
        if [[ "${expect_flag}" == "present" ]]; then
            [[ -f "${SCRIPT_DIR}/route.advisory" ]] || exit 1
        else
            [[ ! -f "${SCRIPT_DIR}/route.advisory" ]] || exit 1
        fi
    ); then pass "${name}"; else fail "${name}" "assertion failed"; fi
}

test_route_advisory "tunnel fail + ipsec0 adds advisory" 1 "false" "present"

if (
    PATH="${TMP}:${PATH}"
    # shellcheck disable=SC1090
    source "${TMP}/helpers.sh"
    SCRIPT_DIR="${TMP}/rt-clear"
    mkdir -p "${SCRIPT_DIR}"
    : > "${SCRIPT_DIR}/route.advisory"
    NOTIFY_BIN="${TMP}/notify.sh"
    OK_TUNNEL="true"
    REMOTE_LAN_IP="192.0.2.1"
    ADVISORIES=""
    append_advisory() { :; }
    check_target_route
    [[ ! -f "${SCRIPT_DIR}/route.advisory" ]]
); then pass "healthy tunnel clears route.advisory"
else fail "healthy tunnel clears route.advisory" "flag still present"
fi

cat > "${TMP}/route" <<'EOF'
#!/bin/bash
if [[ "$*" == *get* ]]; then
  echo "   interface: en0"
fi
EOF
chmod +x "${TMP}/route"

test_route_advisory "en0 route does not advise" 0 "false" "absent"

summary
