#!/bin/zsh
# Install the TV failover daemon (whole VLAN during home ISP outage).
#   zsh mac/udm-install-failover.zsh [--config <file>]
# Agent must not run this — the operator runs the one-liner.
emulate -L zsh
setopt pipe_fail
autoload -U colors && colors

TVFO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="${TVFO_ROOT}/config/site.env"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --config) CONFIG="$2"; shift 2 ;;
    --help|-h) print -r -- "Usage: zsh $0 [--config <file>]"; exit 0 ;;
    *) print -r -- "Unknown arg: $1" >&2; exit 2 ;;
  esac
done

STAMP=$(date +%Y%m%d%H%M%S)
REPORT="$HOME/Downloads/udm-failover-install-${STAMP}.txt"
WORK=$(mktemp -d /tmp/tvfo-foinst.XXXXXX) || exit 1
LOG=$WORK/step.log
UDM_BACKUP="/data/tv-failover/backup-${STAMP}"
MAC_BACKUP="$HOME/Downloads/udm-backup-${STAMP}"

STEPS=(
  "Prerequisites (route test + HOME_WAN_IP)"
  "SSH to gateway"
  "Refuse if already in failover"
  "Backup"
  "Copy failover files"
  "Install and start tv-failover.service"
  "status mode=normal guard=ok"
  "First pass in log"
  "Test email"
)

source "${TVFO_ROOT}/mac/lib/gates.zsh"

UDM="" HOME_WAN_IP="" HOME_DDNS="" EXIT_NODES="" V30_CIDR=""

load_site_env() {
  [[ -f "${CONFIG}" ]] || return 1
  set -a
  # shellcheck disable=SC1090
  source "${CONFIG}"
  set +a
}

tvfo_yes() {
  local prompt="$1"
  if [[ "${TVFO_YES:-}" == "1" ]]; then
    print -r -- "${prompt} [TVFO_YES=1 → y]"
    return 0
  fi
  print -r -- "${prompt} [y/N]"
  local a
  read -r a
  [[ "${a}" == [yY] || "${a}" == [yY][eE][sS] ]]
}

remote() { "${SSH[@]}" "$@"; }

ask_copy() {
  local src="$1" dest="$2"
  scp -o ControlPath=$WORK/cm -o BatchMode=yes -o StrictHostKeyChecking=accept-new \
    "${src}" "root@${UDM}:${dest}"
}

s_prereq() {
  load_site_env || { print -r -- "Missing ${CONFIG}" >>$LOG; return 1; }
  [[ -n "${UDM:-}" && "${UDM}" != REPLACE_WITH_* ]] || { print -r -- "Set UDM" >>$LOG; return 1; }
  [[ -n "${V30_CIDR:-}" ]] || { print -r -- "Run survey first" >>$LOG; return 1; }
  [[ -n "${EXIT_NODES:-}" && "${EXIT_NODES}" != REPLACE_WITH_* ]] || { print -r -- "Set EXIT_NODES" >>$LOG; return 1; }
  [[ -n "${HOME_WAN_IP:-}" && "${HOME_WAN_IP}" != REPLACE_WITH_* ]] || {
    print -r -- "Set HOME_WAN_IP (fixed home ISP WAN IP; not DDNS)" >>$LOG
    return 1
  }
  tvfo_yes "Confirm: Task 3 one-TV route test passed (TV 1 via exit node; other TV and UDM unchanged)." || {
    print -r -- "Route test not confirmed" >>$LOG
    return 1
  }
  DONE+=("prereqs ok; HOME_WAN_IP=${HOME_WAN_IP}")
}

s_ssh() {
  load_site_env
  tvfo_ssh_setup "${UDM}"
  if ! remote true >>$LOG 2>&1; then
    print -r -- "SSH BatchMode to root@${UDM} failed" >>$LOG
    return 1
  fi
  remote "/data/tv-failover/guard.sh check" >>$LOG 2>&1 || {
    print -r -- "guard.sh check failed — run Task 2 installer first" >>$LOG
    return 1
  }
  DONE+=("SSH + guard ok")
}

s_refuse_active() {
  local st
  st="$(remote "/data/tv-failover/failover.sh status" 2>>$LOG)" || st=""
  print -r -- "status_before=${st}" >>$LOG
  if print -r -- "${st}" | grep -q 'mode=tailscale'; then
    print -r -- "Refuse install while mode=tailscale. Wait for normal, or force-normal by hand." >>$LOG
    return 1
  fi
  DONE+=("not in failover (or service not installed yet)")
}

s_backup() {
  remote "mkdir -p '${UDM_BACKUP}' && ip rule > '${UDM_BACKUP}/ip-rule.txt' && ip route show table all > '${UDM_BACKUP}/ip-route-all.txt' && iptables-save > '${UDM_BACKUP}/iptables-save.txt' && ls -la '${UDM_BACKUP}'" >>$LOG 2>&1 || return 1
  mkdir -p "${MAC_BACKUP}"
  scp -o ControlPath=$WORK/cm -o BatchMode=yes -r "root@${UDM}:${UDM_BACKUP}/." "${MAC_BACKUP}/" >>$LOG 2>&1 || return 1
  print -r -- "backup=${MAC_BACKUP}" >>"${REPORT}"
  DONE+=("backup ${MAC_BACKUP}")
}

s_copy() {
  remote "mkdir -p /data/tv-failover && chmod 700 /data/tv-failover" >>$LOG 2>&1 || return 1
  ask_copy "${TVFO_ROOT}/udm/common.sh" /data/tv-failover/common.sh >>$LOG 2>&1 || return 1
  ask_copy "${TVFO_ROOT}/udm/guard.sh" /data/tv-failover/guard.sh >>$LOG 2>&1 || return 1
  ask_copy "${TVFO_ROOT}/udm/failover.sh" /data/tv-failover/failover.sh >>$LOG 2>&1 || return 1
  ask_copy "${CONFIG}" /data/tv-failover/site.env >>$LOG 2>&1 || return 1
  ask_copy "${TVFO_ROOT}/udm/tv-failover.service" /etc/systemd/system/tv-failover.service >>$LOG 2>&1 || return 1
  remote "chmod 755 /data/tv-failover/common.sh /data/tv-failover/guard.sh /data/tv-failover/failover.sh && chmod 600 /data/tv-failover/site.env && bash -n /data/tv-failover/failover.sh" >>$LOG 2>&1 || {
    print -r -- "bash -n failed on UDM" >>$LOG
    return 1
  }
  DONE+=("files copied; bash -n ok")
}

s_unit() {
  remote "systemctl daemon-reload && systemctl enable tv-failover.service && systemctl restart tv-failover.service" >>$LOG 2>&1 || {
    print -r -- "enable/restart tv-failover.service failed" >>$LOG
    return 1
  }
  DONE+=("tv-failover.service enabled and restarted")
}

s_status() {
  local i=0 st=""
  while (( i < 18 )); do
    st="$(remote "/data/tv-failover/failover.sh status" 2>>$LOG)" || st=""
    print -r -- "status=${st}" >>$LOG
    if print -r -- "${st}" | grep -q 'mode=normal' && print -r -- "${st}" | grep -q 'guard=ok'; then
      print -r -- "status_ok=${st}" >>"${REPORT}"
      DONE+=("status ${st}")
      return 0
    fi
    sleep 5
    i=$((i + 1))
  done
  print -r -- "status never mode=normal guard=ok within 90s (got '${st}')" >>$LOG
  return 1
}

s_log() {
  remote "test -s /data/tv-failover/failover.log && tail -n 20 /data/tv-failover/failover.log" >>$LOG 2>&1 || {
    print -r -- "failover.log empty or missing" >>$LOG
    return 1
  }
  if grep -q "run started\|once mode=" $LOG; then
    DONE+=("log shows daemon activity")
    return 0
  fi
  print -r -- "log missing run/once lines" >>$LOG
  return 1
}

s_email() {
  remote "test -x /data/tunnel-monitor/send-email.sh && /data/tunnel-monitor/send-email.sh '[UDM] TV failover installed' 'tv-failover.service installed ${STAMP}. Firmware updates: only while mode=normal, then re-run this installer.'" >>$LOG 2>&1 || {
    print -r -- "test email failed (helper missing or SMTP)" >>$LOG
    return 1
  }
  DONE+=("test email sent")
}

mkdir -p "$HOME/Downloads"
: > "${REPORT}"
print -r -- "TV failover daemon install ${STAMP}" >>"${REPORT}"
print -r -- "config=${CONFIG}" >>"${REPORT}"

trap 'tvfo_ssh_cleanup; rm -rf $WORK' EXIT
trap 'exit 130' INT TERM

load_site_env || true
print -r -- "$fg_bold[cyan]TV failover: install daemon$reset_color"
print -r -- "Report: ${REPORT}"
print -r -- "Firmware note: update the gateway only while mode=normal, then re-run this installer."

gate 1 s_prereq "Fill HOME_WAN_IP and confirm the Task 3 route test passed."
gate 2 s_ssh    "Task 2 guard + Tailscale must already be installed."
gate 3 s_refuse_active "Wait until failover.sh status shows mode=normal (or first install)."
gate 4 s_backup "Need write access to /data/tv-failover and scp back to this Mac."
gate 5 s_copy   "Copy failed or bash -n failed on the UDM."
gate 6 s_unit   "systemctl enable/restart tv-failover.service failed. journalctl -u tv-failover."
gate 7 s_status "Within 90s: failover.sh status must be mode=normal … guard=ok."
gate 8 s_log    "failover.log must show run started / once after start."
gate 9 s_email  "Need /data/tunnel-monitor/send-email.sh and working SMTP in Tunnel Monitor config.env."

print -r -- ""
print -r -- "Report written: ${REPORT}"
summary
print -r -- "$fg_bold[green]Failover daemon installed. Dry-run on the UDM: /data/tv-failover/failover.sh --dry-run once$reset_color"
exit 0
