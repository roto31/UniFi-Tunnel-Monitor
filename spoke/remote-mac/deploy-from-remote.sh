#!/bin/bash
# =============================================================================
# Deploy tunnel-monitor Mac payload on a remote-site LAN Mac.
# Run ON the remote Mac (or via SSH to it), not on the hub Mac.
#
# Usage (on remote Mac):
#   export PUBLIC_MAC_SRC="/path/to/UniFi-Tunnel-Monitor/mac"
#   sudo bash deploy-from-remote.sh
#
# Prerequisites:
#   - Site-to-site VPN up (ping hub LAN gateway works)
#   - Spoke gateway monitor installed (recommended for dedup)
# =============================================================================

set -euo pipefail

DEPLOY_ARGS=("$@")

show_help() {
    cat <<'EOF'
deploy-from-remote.sh — install Mac tunnel monitor on a spoke-site Mac

USAGE
    export PUBLIC_MAC_SRC="/path/to/UniFi-Tunnel-Monitor/mac"
    sudo bash deploy-from-remote.sh
    sudo bash deploy-from-remote.sh --no-prompt
    bash deploy-from-remote.sh --help

mac/install.sh performs the guided config walkthrough on a TTY.
EOF
}

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    show_help
    exit 0
fi

if [[ "$(id -u)" -ne 0 ]]; then
    echo "ERROR: Run as root: sudo bash $0" >&2
    exit 2
fi

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PUBLIC_MAC_SRC="${PUBLIC_MAC_SRC:-}"

if [[ -z "${PUBLIC_MAC_SRC}" ]]; then
    echo "ERROR: Set PUBLIC_MAC_SRC to the mac/ directory from this repo." >&2
    exit 2
fi

if [[ ! -f "${PUBLIC_MAC_SRC}/install.sh" ]]; then
    echo "ERROR: ${PUBLIC_MAC_SRC}/install.sh not found." >&2
    exit 2
fi

echo "==> Running mac/install.sh"
cd "${PUBLIC_MAC_SRC}"
bash install.sh "${DEPLOY_ARGS[@]+"${DEPLOY_ARGS[@]}"}"

TARGET="/opt/tunnel-monitor/config.env"
if [[ ! -f "${TARGET}" ]] || grep -q 'REPLACE_WITH_' "${TARGET}" 2>/dev/null; then
    install -m 0600 "${SCRIPT_DIR}/config.env.template" "${TARGET}"
    echo "==> Installed spoke config.env.template"
    WALKTHROUGH_LIB="${SCRIPT_DIR}/../../scripts/lib/walkthrough.sh"
    if [[ -f "${WALKTHROUGH_LIB}" ]]; then
        # shellcheck source=../../scripts/lib/walkthrough.sh
        source "${WALKTHROUGH_LIB}"
        if walkthrough_should_prompt "${DEPLOY_ARGS[@]+"${DEPLOY_ARGS[@]}"}" \
            && walkthrough_config_needs_fill "${TARGET}"; then
            walkthrough_fill_common_monitor "${TARGET}" "${TARGET}" \
                "https://github.com/roto31/UniFi-Tunnel-Monitor/blob/main/PLACEHOLDERS.md"
            chmod 0600 "${TARGET}"
        fi
    fi
fi

if [[ -f /opt/tunnel-monitor/.ssh/id_ed25519.pub ]]; then
    echo "==> Add this public key to spoke gateway root authorized_keys if not already:"
    cat /opt/tunnel-monitor/.ssh/id_ed25519.pub
    echo
    echo "  ssh root@REPLACE_WITH_SPOKE_GATEWAY_LAN_IP 'mkdir -p ~/.ssh && chmod 700 ~/.ssh && cat >> ~/.ssh/authorized_keys'"
fi

cat <<EOF

==> Install complete.

Next:
  sudo nano /opt/tunnel-monitor/config.env
  tunnel-check --test-email
  tunnel-check --ssh-test
  tunnel-check

See docs/spoke-monitoring.md in this repo.

EOF
