#!/bin/bash
# =============================================================================
# walkthrough.sh — TTY-gated prompts for install scripts (no secrets echoed)
# =============================================================================
# Source from installers:
#   # shellcheck source=walkthrough.sh
#   source "${REPO_ROOT}/scripts/lib/walkthrough.sh"
#
# Usage pattern:
#   if walkthrough_should_prompt "$@"; then
#       walkthrough_header "/path/to/script-or-config"
#       walkthrough_ask SMTP_SERVER "SMTP server" "Where to get it..." "https://..." ""
#       ...
#       walkthrough_apply_config "/path/to/config.env"
#   fi
#
# Environment:
#   WALKTHROUGH_NO_PROMPT=1  — disable prompts (same as --no-prompt)
# =============================================================================

# Avoid double-sourcing.
if [[ -n "${_WALKTHROUGH_SH_LOADED:-}" ]]; then
    return 0 2>/dev/null || true
fi
_WALKTHROUGH_SH_LOADED=1

# Collected KEY=VALUE pairs (non-secret values only logged by callers).
declare -a WALKTHROUGH_PAIRS=()

walkthrough_should_prompt() {
    if [[ "${WALKTHROUGH_NO_PROMPT:-}" == "1" ]]; then
        return 1
    fi
    local arg
    for arg in "$@"; do
        if [[ "${arg}" == "--no-prompt" ]]; then
            return 1
        fi
    done
    [[ -t 0 && -t 1 ]]
}

walkthrough_header() {
    local script_path="${1:-}"
    local docs_url="${2:-}"
    printf '\n\033[1;36m==>\033[0m \033[1mGuided setup\033[0m\n'
    if [[ -n "${script_path}" ]]; then
        printf '    Script / config: \033[1m%s\033[0m\n' "${script_path}"
    fi
    if [[ -n "${docs_url}" ]]; then
        printf '    Docs: %s\n' "${docs_url}"
    fi
    printf '    Tip: press Enter to keep the default; type ? for more detail.\n\n'
}

# walkthrough_ask KEY LABEL INFO URL [DEFAULT] [--secret]
walkthrough_ask() {
    local key="${1:?}"
    local label="${2:?}"
    local info="${3:-}"
    local url="${4:-}"
    local default="${5:-}"
    local secret=0
    if [[ "${6:-}" == "--secret" ]]; then
        secret=1
    fi

    local prompt value
    while true; do
        if [[ -n "${info}" ]]; then
            printf '  \033[0;36m%s\033[0m\n' "${info}"
        fi
        if [[ -n "${url}" ]]; then
            printf '  Link: %s\n' "${url}"
        fi
        if [[ "${secret}" -eq 1 ]]; then
            prompt="${label}"
            [[ -n "${default}" ]] && prompt="${prompt} [default hidden]"
            printf '  %s: ' "${prompt}"
            # shellcheck disable=SC2162
            read -r -s value
            printf '\n'
        else
            if [[ -n "${default}" ]]; then
                printf '  %s [%s]: ' "${label}" "${default}"
            else
                printf '  %s: ' "${label}"
            fi
            # shellcheck disable=SC2162
            read -r value
        fi

        if [[ "${value}" == "?" ]]; then
            printf '  Detail: %s\n' "${info:-no extra detail}"
            [[ -n "${url}" ]] && printf '  URL: %s\n' "${url}"
            continue
        fi
        if [[ -z "${value}" ]]; then
            value="${default}"
        fi
        if [[ -z "${value}" ]]; then
            printf '  WARN: value required for %s\n' "${key}" >&2
            continue
        fi
        if [[ "${value}" == *"REPLACE_WITH_"* ]]; then
            printf '  WARN: replace the REPLACE_WITH_* placeholder for %s\n' "${key}" >&2
            continue
        fi
        break
    done

    WALKTHROUGH_PAIRS+=("${key}=${value}")
}

walkthrough_reset_pairs() {
    WALKTHROUGH_PAIRS=()
}

# Merge KEY=VALUE pairs into an existing config.env atomically (0600).
# Existing non-placeholder values are preserved unless --force-all.
walkthrough_apply_config() {
    local config_path="${1:?}"
    local force_all="${2:-}"
    local tmp out pair key value line cur_key cur_val skip updated

    if [[ ! -f "${config_path}" ]]; then
        printf 'ERROR: config not found: %s\n' "${config_path}" >&2
        return 1
    fi
    if [[ "${#WALKTHROUGH_PAIRS[@]}" -eq 0 ]]; then
        return 0
    fi

    tmp="$(mktemp "${TMPDIR:-/tmp}/walkthrough.XXXXXX")"
    out="$(mktemp "${TMPDIR:-/tmp}/walkthrough.XXXXXX")"
    cp "${config_path}" "${tmp}"

    for pair in "${WALKTHROUGH_PAIRS[@]}"; do
        key="${pair%%=*}"
        value="${pair#*=}"
        skip=0
        if [[ "${force_all}" != "--force-all" ]] && grep -E "^${key}=" "${tmp}" >/dev/null 2>&1; then
            cur_val="$(grep -E "^${key}=" "${tmp}" | head -1)"
            cur_val="${cur_val#*=}"
            cur_val="${cur_val#\"}"
            cur_val="${cur_val%\"}"
            if [[ -n "${cur_val}" && "${cur_val}" != REPLACE_WITH_* ]]; then
                skip=1
            fi
        fi
        if [[ "${skip}" -eq 1 ]]; then
            continue
        fi
        updated=0
        : > "${out}"
        while IFS= read -r line || [[ -n "${line}" ]]; do
            if [[ "${line}" == "${key}="* ]]; then
                printf '%s="%s"\n' "${key}" "${value}" >> "${out}"
                updated=1
            else
                printf '%s\n' "${line}" >> "${out}"
            fi
        done < "${tmp}"
        if [[ "${updated}" -eq 0 ]]; then
            printf '%s="%s"\n' "${key}" "${value}" >> "${out}"
        fi
        mv "${out}" "${tmp}"
        out="$(mktemp "${TMPDIR:-/tmp}/walkthrough.XXXXXX")"
    done
    rm -f "${out}"

    chmod 0600 "${tmp}"
    mv "${tmp}" "${config_path}"
    chmod 0600 "${config_path}"
}

walkthrough_config_needs_fill() {
    local config_path="${1:?}"
    [[ -f "${config_path}" ]] || return 1
    grep -q 'REPLACE_WITH_' "${config_path}" 2>/dev/null
}

# Prompt for standard Mac / UniFi SMTP+topology keys still marked REPLACE_WITH_*.
walkthrough_fill_common_monitor() {
    local config_path="${1:?}"
    local script_label="${2:-${config_path}}"
    local docs_url="${3:-https://github.com/roto31/UniFi-Tunnel-Monitor/blob/main/PLACEHOLDERS.md}"

    walkthrough_reset_pairs
    walkthrough_header "${script_label}" "${docs_url}"

    _wt_maybe_ask "${config_path}" SMTP_SERVER "SMTP server" \
        "Hostname of your mail provider SMTP submission server (STARTTLS)." \
        "https://github.com/roto31/UniFi-Tunnel-Monitor/blob/main/PLACEHOLDERS.md" \
        "smtp.mail.me.com"
    _wt_maybe_ask "${config_path}" SMTP_PORT "SMTP port" \
        "Usually 587 for STARTTLS submission." "" "587"
    _wt_maybe_ask "${config_path}" SMTP_USER "SMTP username (email)" \
        "Full email used to authenticate to SMTP." "" ""
    _wt_maybe_ask "${config_path}" SMTP_PASSWORD "App-specific password" \
        "Generate an app-specific password from Apple ID / Google / Fastmail. Never your main password." \
        "https://appleid.apple.com/account/manage" "" --secret
    _wt_maybe_ask "${config_path}" ALERT_FROM "From address" \
        "From header on alerts; often must match SMTP_USER." "" ""
    _wt_maybe_ask "${config_path}" ALERT_TO "Alert recipient" \
        "Inbox that receives tunnel down and recovery alerts." "" ""
    _wt_maybe_ask "${config_path}" SUBJECT_PREFIX "Email subject prefix" \
        "Short tag such as [MAC] or [ROUTER]." "" "[MAC]"
    _wt_maybe_ask "${config_path}" REMOTE_LAN_IP "Remote LAN gateway IP" \
        "Far-site LAN gateway reachable only through the tunnel." \
        "https://github.com/roto31/UniFi-Tunnel-Monitor/wiki/Topology" ""
    _wt_maybe_ask "${config_path}" REMOTE_WAN_IP "Remote public IP (expected)" \
        "Expected public IPv4 of the far site." "" ""
    _wt_maybe_ask "${config_path}" REMOTE_DDNS "DDNS hostname" \
        "Dynamic DNS hostname for the far site public IP." \
        "https://github.com/roto31/UniFi-Tunnel-Monitor/wiki/No-IP-Far-End-Updater" ""

    if [[ "${#WALKTHROUGH_PAIRS[@]}" -gt 0 ]]; then
        walkthrough_apply_config "${config_path}"
        printf '\033[1;32m==>\033[0m Wrote prompted values to %s\n' "${config_path}"
    else
        printf '==> No REPLACE_WITH_* prompts needed for common keys.\n'
    fi
}

_wt_maybe_ask() {
    local config_path="${1:?}"
    local key="${2:?}"
    local label="${3:?}"
    local info="${4:-}"
    local url="${5:-}"
    local default="${6:-}"
    local secret_flag="${7:-}"
    local line current

    line="$(grep -E "^${key}=" "${config_path}" 2>/dev/null | head -1 || true)"
    [[ -n "${line}" ]] || return 0
    current="${line#*=}"
    current="${current#\"}"
    current="${current%\"}"
    if [[ "${current}" != REPLACE_WITH_* && -n "${current}" ]]; then
        return 0
    fi
    if [[ "${secret_flag}" == "--secret" ]]; then
        walkthrough_ask "${key}" "${label}" "${info}" "${url}" "" --secret
    else
        walkthrough_ask "${key}" "${label}" "${info}" "${url}" "${default}"
    fi
}

walkthrough_fill_router_dedup() {
    local config_path="${1:?}"
    _wt_maybe_ask "${config_path}" ROUTER_HOST "Router LAN IP (SSH)" \
        "LAN IP of the UniFi gateway for SSH dedup." "" ""
    _wt_maybe_ask "${config_path}" ROUTER_USER "SSH user" \
        "SSH username on the UniFi gateway (often root)." "" "root"
    if [[ "${#WALKTHROUGH_PAIRS[@]}" -gt 0 ]]; then
        walkthrough_apply_config "${config_path}"
    fi
}

walkthrough_fill_wan_guard() {
    local config_path="${1:?}"
    walkthrough_reset_pairs
    walkthrough_header "${config_path}" \
        "https://github.com/roto31/UniFi-Tunnel-Monitor/blob/main/PLACEHOLDERS.md"
    _wt_maybe_ask "${config_path}" WAN_GUARD_INTERFACE "Primary WAN interface" \
        "Linux interface for primary public WAN (ip -4 addr)." "" ""
    _wt_maybe_ask "${config_path}" WAN_GUARD_HOSTNAME "DDNS hostname" \
        "Hostname remotes dial for the hub public WAN." "" ""
    _wt_maybe_ask "${config_path}" WAN_GUARD_NOIP_USER "No-IP username" \
        "DDNS provider account username." \
        "https://www.noip.com/members/dns/" ""
    _wt_maybe_ask "${config_path}" WAN_GUARD_NOIP_PASS "No-IP password / token" \
        "DDNS provider password or API token." \
        "https://www.noip.com/integrate/response" "" --secret
    if [[ "${#WALKTHROUGH_PAIRS[@]}" -gt 0 ]]; then
        walkthrough_apply_config "${config_path}"
        printf '\033[1;32m==>\033[0m Wrote wan-guard values to %s\n' "${config_path}"
    fi
}
