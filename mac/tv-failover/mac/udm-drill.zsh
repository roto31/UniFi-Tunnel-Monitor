#!/bin/zsh
# TV failover drills. Never stop tun1 or change the site-to-site VPN.
#   zsh mac/udm-drill.zsh home-wan|exit-node|reboot|vpn-only [--config <file>]
# Dead-man and drill-flag TTL (minutes, cap 30): home-wan 20, exit-node 25, vpn-only 10, reboot 25.
emulate -L zsh
setopt pipe_fail
autoload -U colors && colors

TVFO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="${TVFO_ROOT}/config/site.env"
DRILL=""
TVFO_DRILL_NAMES="home-wan|exit-node|reboot|vpn-only"

tvfo_drill_usage() {
  print -r -- "Usage: zsh $0 ${TVFO_DRILL_NAMES} [--config <file>]"
  print -r -- "Valid drills: home-wan, exit-node, reboot, vpn-only"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    home-wan|exit-node|reboot|vpn-only) DRILL="$1"; shift ;;
    --config) CONFIG="$2"; shift 2 ;;
    --help|-h)
      tvfo_drill_usage
      exit 0
      ;;
    *)
      print -r -- "Unknown arg: $1" >&2
      tvfo_drill_usage >&2
      exit 2
      ;;
  esac
done

[[ -n "${DRILL}" ]] || { tvfo_drill_usage >&2; exit 2; }

# Expected length + 5 min, capped at 30.
typeset -A DRILL_MINUTES
DRILL_MINUTES=(home-wan 20 exit-node 25 vpn-only 10 reboot 25)
MINUTES="${DRILL_MINUTES[$DRILL]}"
(( MINUTES > 30 )) && MINUTES=30

STAMP=$(date +%Y%m%d%H%M%S)
REPORT="$HOME/Downloads/udm-drill-${DRILL}-${STAMP}.txt"
WORK=$(mktemp -d /tmp/tvfo-drill.XXXXXX) || exit 1
LOG=$WORK/step.log
NEED_DEADMAN=0
NEED_FORCE=0
PRE_IP=""
EXPIRES_LOCAL=""
EXPIRES_EPOCH=0
SWITCH_EPOCH=0
RETURN_PATH=""

case "${DRILL}" in
  home-wan)
    STEPS=(
      "SSH and status normal"
      "Arm dead-man + set home ISP drill flag"
      "Wait for mode=tailscale (primary exit node)"
      "Both TVs via tailscale0; UDM unchanged"
      "Switch email + play video 5 min"
      "Clear flag; wait for mode=normal"
      "Cancel dead-man; final normal"
    )
    ;;
  exit-node)
    STEPS=(
      "SSH; bootstrap home ISP outage if needed"
      "Arm/refresh dead-man + home ISP flag"
      "Primary exit Tailscale off → backup exit"
      "Primary exit Tailscale back"
      "Clear flag; wait for mode=normal"
      "Cancel dead-man; final normal"
    )
    ;;
  reboot)
    STEPS=(
      "Warn and confirm optional reboot"
      "SSH; ensure mode=tailscale + flag"
      "Reboot UDM; wait for SSH"
      "Boot: mode=normal guard=ok service up"
      "Re-arm dead-man + flag; wait for failover"
      "Clear flag; wait for mode=normal"
      "Cancel dead-man; final normal"
    )
    ;;
  vpn-only)
    STEPS=(
      "SSH and status normal"
      "Arm dead-man + VPN-only drill flag"
      "Watch 5 min: stay normal / not-home-wan"
      "Clear flag; cancel dead-man; final normal"
    )
    ;;
esac

source "${TVFO_ROOT}/mac/lib/gates.zsh"
# shellcheck disable=SC1091
source "${TVFO_ROOT}/mac/lib/playback-wait.zsh"
# shellcheck disable=SC1091
source "${TVFO_ROOT}/mac/lib/drill-entry.zsh"
# shellcheck disable=SC1091
source "${TVFO_ROOT}/mac/lib/deadman-extend.zsh"

UDM="" TUNNEL_PEER="" EXIT_NODES="" EXIT_NODE_NAMES="" V30_IF="" V30_CIDR=""
TEST_TV_IP="" OTHER_TV_IP="" HOME_WAN_IP=""

load_site_env() {
  [[ -f "${CONFIG}" ]] || return 1
  set -a
  # shellcheck disable=SC1090
  source "${CONFIG}"
  set +a
}

# Label for exit node at 1-based index from EXIT_NODE_NAMES / EXIT_NODES.
exit_node_label() {
  local idx="${1:-1}" names nodes
  names=("${(@s:|:)EXIT_NODE_NAMES}")
  nodes=(${=EXIT_NODES})
  if [[ -n "${names[$idx]:-}" && "${names[$idx]}" != REPLACE_WITH_* ]]; then
    print -r -- "${names[$idx]}"
    return 0
  fi
  if [[ -n "${nodes[$idx]:-}" && "${nodes[$idx]}" != REPLACE_WITH_* ]]; then
    print -r -- "${nodes[$idx]}"
    return 0
  fi
  if [[ "${idx}" -eq 1 ]]; then
    print -r -- "primary exit node"
  else
    print -r -- "backup exit node"
  fi
}

exit_node_id() {
  local idx="${1:-1}" nodes
  nodes=(${=EXIT_NODES})
  print -r -- "${nodes[$idx]:-}"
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

sync_failover() {
  ask_copy "${TVFO_ROOT}/udm/common.sh" /data/tv-failover/common.sh >>$LOG 2>&1 || return 1
  ask_copy "${TVFO_ROOT}/udm/failover.sh" /data/tv-failover/failover.sh >>$LOG 2>&1 || return 1
  remote "chmod 755 /data/tv-failover/failover.sh /data/tv-failover/common.sh && systemctl restart tv-failover.service" >>$LOG 2>&1 || return 1
  sleep 2
}

local_expiry() {
  local mins="${1:-${MINUTES}}"
  # macOS: date -v+NMinutes
  date -v+"${mins}"M '+%Y-%m-%d %H:%M:%S %Z' 2>/dev/null || date -d "+${mins} minutes" '+%Y-%m-%d %H:%M:%S %Z' 2>/dev/null || print -r -- "(+${mins} min)"
}

cancel_deadman() {
  (( NEED_DEADMAN )) || return 0
  remote "systemctl stop tv-failover-deadman.timer tv-failover-deadman.service 2>/dev/null; systemctl reset-failed tv-failover-deadman.service tv-failover-deadman.timer 2>/dev/null; true" >>$LOG 2>&1 || true
  print -r -- "deadman_cancelled=1" >>"${REPORT}"
  NEED_DEADMAN=0
}

force_cleanup() {
  if (( NEED_FORCE || NEED_DEADMAN )); then
    print -r -- "$fg_bold[yellow]Cleanup: force-normal + cancel dead-man$reset_color"
    remote "/data/tv-failover/failover.sh force-normal" >>$LOG 2>&1 || true
    cancel_deadman
    NEED_FORCE=0
  fi
}

cleanup() {
  force_cleanup
  tvfo_ssh_cleanup
  rm -rf $WORK
}

arm_deadman() {
  local mins="${1:-${MINUTES}}"
  remote "systemctl stop tv-failover-deadman.timer tv-failover-deadman.service 2>/dev/null; systemctl reset-failed tv-failover-deadman.service tv-failover-deadman.timer 2>/dev/null; true" >>$LOG 2>&1
  remote "systemd-run --unit=tv-failover-deadman --on-active=${mins}min /data/tv-failover/failover.sh force-normal" >>$LOG 2>&1 || return 1
  NEED_DEADMAN=1
  NEED_FORCE=1
  EXPIRES_EPOCH=$(( $(date +%s) + mins * 60 ))
  EXPIRES_LOCAL="$(local_expiry "${mins}")"
  print -r -- "deadman_minutes=${mins} expires_local=${EXPIRES_LOCAL} expires_epoch=${EXPIRES_EPOCH}" >>"${REPORT}"
  print -r -- "$fg_bold[cyan]Dead-man: ${mins} min → force-normal at ${EXPIRES_LOCAL}$reset_color"
  print -r -- "$fg_bold[cyan]Drill flag TTL: ${mins} min (same expiry)$reset_color"
}

# home ISP: if under 12 min left, re-arm dead-man + home-wan flag for +15 min (cap 30).
ensure_home_wan_deadline() {
  local left mins
  left="$(deadman_secs_left "${EXPIRES_EPOCH}")"
  if ! deadman_need_extend "${left}"; then
    return 0
  fi
  mins="$(deadman_extend_minutes)"
  print -r -- "$fg_bold[yellow]Dead-man under 12 min (${left}s left); re-arming dead-man + drill flag for +${mins} min$reset_color"
  arm_deadman "${mins}" || return 1
  remote "/data/tv-failover/failover.sh drill-set --vpn-down --home-wan-down --minutes ${mins}" >>$LOG 2>&1 || return 1
  print -r -- "deadline_extended minutes=${mins} expires_local=${EXPIRES_LOCAL} left_was=${left}" >>"${REPORT}"
  print -r -- "$fg_bold[cyan]New expiry: ${EXPIRES_LOCAL}$reset_color"
}

wait_status() {
  local want="$1" secs="${2:-150}" i=0 st=""
  while (( i * 5 < secs )); do
    st="$(remote "/data/tv-failover/failover.sh status" 2>>$LOG)" || st=""
    print -r -- "poll status=${st}" >>$LOG
    if print -r -- "${st}" | grep -q "${want}"; then
      print -r -- "${st}"
      return 0
    fi
    sleep 5
    i=$((i + 1))
  done
  print -r -- "timeout waiting for ${want} (last=${st})" >>$LOG
  return 1
}

route_dev() {
  local from="$1"
  remote "ip -4 route get 1.1.1.1 from ${from} iif ${V30_IF}" 2>>$LOG
}

# ---------- home-wan ----------
s_home_wan_ssh() {
  load_site_env || return 1
  [[ -n "${UDM:-}" && -n "${TEST_TV_IP:-}" && -n "${OTHER_TV_IP:-}" && -n "${V30_IF:-}" ]] || {
    print -r -- "Need UDM TEST_TV_IP OTHER_TV_IP V30_IF" >>$LOG
    return 1
  }
  tvfo_ssh_setup "${UDM}"
  remote true >>$LOG 2>&1 || return 1
  sync_failover || { print -r -- "copy/restart failover.sh failed" >>$LOG; return 1; }
  local st
  st="$(remote "/data/tv-failover/failover.sh status" 2>>$LOG)" || return 1
  print -r -- "${st}" | grep -q 'mode=normal' && print -r -- "${st}" | grep -q 'guard=ok' || {
    print -r -- "Need mode=normal guard=ok (got ${st})" >>$LOG
    return 1
  }
  DONE+=("SSH; synced failover.sh; ${st}")
}

s_home_wan_arm() {
  arm_deadman || return 1
  remote "/data/tv-failover/failover.sh drill-set --vpn-down --home-wan-down --minutes ${MINUTES}" >>$LOG 2>&1 || return 1
  DONE+=("dead-man + home-wan flag ${MINUTES} min until ${EXPIRES_LOCAL}")
}

s_home_wan_switch() {
  local st primary
  primary="$(exit_node_id 1)"
  st="$(wait_status 'mode=tailscale' 180)" || return 1
  if [[ -n "${primary}" ]] && ! exit_node_has_primary "${st}" "${primary}"; then
    print -r -- "${st}" >>$LOG
    if ! print -r -- "${st}" | grep -q 'mode=tailscale'; then
      return 1
    fi
  fi
  SWITCH_EPOCH="$(date +%s)"
  print -r -- "switched=${st} switch_epoch=${SWITCH_EPOCH}" >>"${REPORT}"
  print -r -- "switch_epoch=${SWITCH_EPOCH}" >>$LOG
  DONE+=("switched ${st}")
}

# Block until SWITCH_EPOCH + playback_required_secs, mode=tailscale the whole time.
# Enter before the deadline is ignored. Fail if mode leaves tailscale.
wait_playback_on_tailscale() {
  local need left now st deadline
  ensure_home_wan_deadline || return 1
  need="$(playback_required_secs)"
  if [[ "${SWITCH_EPOCH}" -le 0 ]]; then
    SWITCH_EPOCH="$(date +%s)"
    print -r -- "switch_epoch missing; starting playback clock now (${SWITCH_EPOCH})" >>$LOG
  fi
  deadline=$(( SWITCH_EPOCH + need ))
  print -r -- "$fg_bold[cyan]Play video on BOTH Apple TVs. Stay on Tailscale for $(playback_fmt "${need}") from switch time.$reset_color"
  print -r -- "Countdown from switch; Enter is ignored until it hits 0:00 (mode must stay tailscale)."
  while true; do
    now="$(date +%s)"
    left="$(playback_remaining "${SWITCH_EPOCH}" "${now}" "${need}")"
    st="$(remote "/data/tv-failover/failover.sh status" 2>>$LOG)" || st=""
    if ! print -r -- "${st}" | grep -q 'mode=tailscale'; then
      print -r -- "mode left tailscale during playback wait (status=${st})" >>$LOG
      return 1
    fi
    if [[ "${left}" -eq 0 ]]; then
      ensure_home_wan_deadline || return 1
      print -r -- ""
      print -r -- "$fg_bold[green]Playback window complete ($(playback_fmt "${need}")). Press Enter to continue.$reset_color"
      local a
      read -r a
      print -r -- "playback_ok need=${need}s switch_epoch=${SWITCH_EPOCH} end=$(date +%s)" >>"${REPORT}"
      return 0
    fi
    printf '\r  remaining %s  (status: %s)   ' "$(playback_fmt "${left}")" "${st}"
    sleep 5
  done
}

s_home_wan_paths() {
  PRE_IP="$(remote "curl -4 -fsS --max-time 10 https://api.ipify.org" 2>>$LOG)" || true
  local t o u
  t="$(route_dev "${TEST_TV_IP}")"
  o="$(route_dev "${OTHER_TV_IP}")"
  u="$(remote "ip -4 route get 1.1.1.1" 2>>$LOG)"
  print -r -- "tv=${t}" >>$LOG
  print -r -- "other=${o}" >>$LOG
  print -r -- "udm=${u}" >>$LOG
  print -r -- "${t}" | grep -q 'dev tailscale0' || { print -r -- "TV 1 not on tailscale0" >>$LOG; return 1; }
  print -r -- "${o}" | grep -q 'dev tailscale0' || { print -r -- "Other TV not on tailscale0" >>$LOG; return 1; }
  if print -r -- "${u}" | grep -q 'dev tailscale0'; then
    print -r -- "UDM on tailscale0" >>$LOG
    return 1
  fi
  local now
  now="$(remote "curl -4 -fsS --max-time 10 https://api.ipify.org" 2>>$LOG)" || true
  if [[ -n "${PRE_IP}" && -n "${now}" && "${PRE_IP}" != "${now}" ]]; then
    print -r -- "public IP changed ${PRE_IP} -> ${now}" >>$LOG
    return 1
  fi
  DONE+=("both TVs on tailscale0; UDM + public IP unchanged")
}

s_home_wan_video() {
  ensure_home_wan_deadline || return 1
  tvfo_yes "Switch email received ([UDM] Apple TVs moved to Tailscale)?" || {
    print -r -- "email not confirmed" >>$LOG
    return 1
  }
  wait_playback_on_tailscale || return 1
  DONE+=("video $(playback_required_secs)s on tailscale + switch email confirmed")
}

s_home_wan_return() {
  ensure_home_wan_deadline || return 1
  local st mark hit
  mark="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  print -r -- "return_watch_start=${mark}" >>"${REPORT}"
  remote "/data/tv-failover/failover.sh drill-clear" >>$LOG 2>&1 || return 1
  st="$(wait_status 'mode=normal' 360)" || return 1
  # 10-ok path logs "-> return …"; dead-man force-normal clears without that line.
  hit="$(remote "awk -v m='${mark}' '\$1 >= m && /-> return / { print; exit }' /data/tv-failover/failover.log" 2>>$LOG)" || hit=""
  if [[ -n "${hit}" ]]; then
    RETURN_PATH="10-ok"
    print -r -- "return_path=10-ok" >>"${REPORT}"
    print -r -- "return_ok_line=${hit}" >>"${REPORT}"
  else
    RETURN_PATH="force-normal"
    print -r -- "return_path=force-normal" >>"${REPORT}"
    print -r -- "Return was dead-man force-normal, not 10-ok recovery (no '-> return' after ${mark})" >>$LOG
    return 1
  fi
  print -r -- "$fg_bold[cyan]Confirm return email ([UDM] Apple TVs back on VPN). Press Enter.$reset_color"
  read -r a
  tvfo_yes "Return email received?" || { print -r -- "return email not confirmed" >>$LOG; return 1; }
  DONE+=("returned ${st}; path=${RETURN_PATH}; email ok")
}

s_home_wan_done() {
  cancel_deadman
  NEED_FORCE=0
  local st
  st="$(remote "/data/tv-failover/failover.sh status" 2>>$LOG)" || return 1
  print -r -- "${st}" | grep -q 'mode=normal' || return 1
  remote "/data/tv-failover/failover.sh drill-status" >>$LOG 2>&1
  DONE+=("final ${st}; dead-man cancelled")
}

# ---------- exit-node ----------
s_ex_ssh() {
  load_site_env || return 1
  [[ -n "${UDM:-}" && -n "${EXIT_NODES:-}" ]] || { print -r -- "Need UDM and EXIT_NODES" >>$LOG; return 1; }
  tvfo_ssh_setup "${UDM}"
  remote true >>$LOG 2>&1 || return 1
  sync_failover || { print -r -- "copy/restart failover.sh failed" >>$LOG; return 1; }
  local st action primary
  primary="${EXIT_NODES%% *}"
  st="$(remote "/data/tv-failover/failover.sh status" 2>>$LOG)" || return 1
  action="$(exit_node_entry_action "${st}")" || {
    print -r -- "Unexpected status (want normal or tailscale): ${st}" >>$LOG
    return 1
  }
  if [[ "${action}" == "continue" ]]; then
    DONE+=("already in failover ${st}")
    return 0
  fi
  # bootstrap from mode=normal: dead-man first, then home-wan flag, wait for primary exit
  print -r -- "mode=normal — starting simulated home ISP outage (dead-man ${MINUTES} min)"
  arm_deadman || return 1
  remote "/data/tv-failover/failover.sh drill-set --vpn-down --home-wan-down --minutes ${MINUTES}" >>$LOG 2>&1 || return 1
  st="$(wait_status 'mode=tailscale' 180)" || {
    print -r -- "Timed out waiting for mode=tailscale after drill flag" >>$LOG
    return 1
  }
  if ! exit_node_has_primary "${st}" "${primary}"; then
    print -r -- "Expected primary exit ${primary} after switch (got ${st})" >>$LOG
    return 1
  fi
  print -r -- "bootstrapped=${st}" >>"${REPORT}"
  DONE+=("bootstrapped outage → ${st}")
}

s_ex_arm() {
  # If Step 1 already armed, only refresh the flag; otherwise arm now.
  if (( ! NEED_DEADMAN )); then
    arm_deadman || return 1
  fi
  remote "/data/tv-failover/failover.sh drill-set --vpn-down --home-wan-down --minutes ${MINUTES}" >>$LOG 2>&1 || return 1
  DONE+=("dead-man + flag ${MINUTES} min until ${EXPIRES_LOCAL}")
}

s_ex_failover() {
  local primary_name secondary secondary_name
  primary_name="$(exit_node_label 1)"
  secondary="$(exit_node_id 2)"
  secondary_name="$(exit_node_label 2)"
  [[ -n "${secondary}" ]] || {
    print -r -- "EXIT_NODES needs a backup (second) entry" >>$LOG
    return 1
  }
  print -r -- "$fg_bold[cyan]Turn OFF Tailscale on the primary exit node (${primary_name}), then press Enter.$reset_color"
  read -r a
  local i=0 st=""
  while (( i < 8 )); do
    sleep 20
    st="$(remote "/data/tv-failover/failover.sh status" 2>>$LOG)" || st=""
    print -r -- "poll ${st}" >>$LOG
    if print -r -- "${st}" | grep -Fq -- "${secondary}"; then
      DONE+=("moved to backup exit ${secondary_name} ${st}")
      print -r -- "secondary=${st}" >>"${REPORT}"
      return 0
    fi
    i=$((i + 1))
  done
  print -r -- "did not move to backup exit ${secondary} (last=${st})" >>$LOG
  return 1
}

s_ex_restore() {
  local primary_name
  primary_name="$(exit_node_label 1)"
  print -r -- "$fg_bold[cyan]Turn Tailscale back ON on the primary exit node (${primary_name}), then press Enter.$reset_color"
  read -r a
  sleep 30
  local st
  st="$(remote "/data/tv-failover/failover.sh status" 2>>$LOG)" || true
  print -r -- "after_primary_back=${st}" >>"${REPORT}"
  DONE+=("primary exit ${primary_name} back; status ${st}")
}

s_ex_return() {
  remote "/data/tv-failover/failover.sh drill-clear" >>$LOG 2>&1 || return 1
  wait_status 'mode=normal' 360 >/dev/null || return 1
  DONE+=("returned to normal")
}

s_ex_done() {
  cancel_deadman
  NEED_FORCE=0
  remote "/data/tv-failover/failover.sh status" >>$LOG 2>&1 || return 1
  DONE+=("dead-man cancelled")
}

# ---------- reboot (optional) ----------
s_rb_warn() {
  print -r -- "$fg_bold[yellow]OPTIONAL: This drill reboots the remote UDM.$reset_color"
  print -r -- "That drops the site-to-site VPN and her network for a few minutes."
  tvfo_yes "Proceed with the reboot drill?" || {
    print -r -- "reboot drill skipped by operator" >>$LOG
    return 1
  }
  load_site_env || return 1
  tvfo_ssh_setup "${UDM}"
  DONE+=("reboot warning acknowledged")
}

s_rb_prep() {
  remote true >>$LOG 2>&1 || return 1
  remote "/data/tv-failover/failover.sh drill-set --vpn-down --home-wan-down --minutes ${MINUTES}" >>$LOG 2>&1 || return 1
  wait_status 'mode=tailscale' 180 >/dev/null || {
    print -r -- "could not reach mode=tailscale before reboot" >>$LOG
    return 1
  }
  arm_deadman || return 1
  DONE+=("in failover; dead-man armed until ${EXPIRES_LOCAL}")
}

s_rb_reboot() {
  print -r -- "$fg_bold[cyan]Rebooting UDM…$reset_color"
  remote "reboot" >>$LOG 2>&1 || true
  NEED_DEADMAN=0  # reboot clears the timer unit
  sleep 20
  local i=0
  while (( i < 60 )); do
    if ssh -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new "root@${UDM}" true 2>/dev/null; then
      tvfo_ssh_setup "${UDM}"
      DONE+=("SSH back after reboot")
      return 0
    fi
    sleep 5
    i=$((i + 1))
  done
  print -r -- "SSH did not return after reboot" >>$LOG
  return 1
}

s_rb_boot() {
  local st
  st="$(wait_status 'mode=normal' 120)" || return 1
  print -r -- "${st}" | grep -q 'guard=ok' || { print -r -- "guard not ok: ${st}" >>$LOG; return 1; }
  remote "systemctl is-active tv-failover.service" >>$LOG 2>&1 || return 1
  DONE+=("boot ${st}; service active")
}

s_rb_rear() {
  arm_deadman || return 1
  remote "/data/tv-failover/failover.sh drill-set --vpn-down --home-wan-down --minutes ${MINUTES}" >>$LOG 2>&1 || return 1
  wait_status 'mode=tailscale' 300 >/dev/null || return 1
  DONE+=("re-armed; failed over again")
}

s_rb_return() {
  remote "/data/tv-failover/failover.sh drill-clear" >>$LOG 2>&1 || return 1
  wait_status 'mode=normal' 360 >/dev/null || return 1
  DONE+=("returned to normal")
}

s_rb_done() {
  cancel_deadman
  NEED_FORCE=0
  DONE+=("dead-man cancelled")
}

# ---------- vpn-only ----------
s_vo_ssh() {
  s_home_wan_ssh
}

s_vo_arm() {
  arm_deadman || return 1
  remote "/data/tv-failover/failover.sh drill-set --vpn-down --minutes ${MINUTES}" >>$LOG 2>&1 || return 1
  DONE+=("vpn-only flag (home WAN stays up) until ${EXPIRES_LOCAL}")
}

s_vo_watch() {
  print -r -- "Watching 5 minutes for stay/not-home-wan (no switch)…"
  local i=0 st="" line=""
  while (( i < 10 )); do
    sleep 30
    st="$(remote "/data/tv-failover/failover.sh status" 2>>$LOG)" || st=""
    line="$(remote "tail -n 3 /data/tv-failover/failover.log" 2>>$LOG)" || true
    print -r -- "watch status=${st}" >>$LOG
    print -r -- "${line}" >>$LOG
    if print -r -- "${st}" | grep -q 'mode=tailscale'; then
      print -r -- "unexpected switch to tailscale" >>$LOG
      return 1
    fi
    i=$((i + 1))
  done
  if ! print -r -- "${line}" | grep -Eq 'not-home-wan|vpn-down'; then
    print -r -- "log missing not-home-wan/vpn-down (got: ${line})" >>$LOG
    return 1
  fi
  DONE+=("stayed normal; not-home-wan/vpn-down in log; no switch")
}

s_vo_done() {
  remote "/data/tv-failover/failover.sh drill-clear" >>$LOG 2>&1 || true
  cancel_deadman
  NEED_FORCE=0
  local st
  st="$(remote "/data/tv-failover/failover.sh status" 2>>$LOG)" || return 1
  print -r -- "${st}" | grep -q 'mode=normal' || return 1
  DONE+=("final ${st}")
}

# ---------- main ----------
mkdir -p "$HOME/Downloads"
: > "${REPORT}"
print -r -- "TV failover drill ${DRILL} ${STAMP}" >>"${REPORT}"
print -r -- "config=${CONFIG} minutes=${MINUTES}" >>"${REPORT}"

trap cleanup EXIT
trap 'exit 130' INT TERM

load_site_env || true
print -r -- "$fg_bold[cyan]TV failover drill: ${DRILL}$reset_color"
print -r -- "Report: ${REPORT}"
print -r -- "Never stops tun1 or changes the site-to-site VPN — drill flag only."

case "${DRILL}" in
  home-wan)
    gate 1 s_home_wan_ssh    "Need mode=normal guard=ok; Task 4 installed."
    gate 2 s_home_wan_arm    "systemd-run dead-man + drill-set --vpn-down --home-wan-down"
    gate 3 s_home_wan_switch "Expect mode=tailscale within ~2.5 min (FAIL_THRESHOLD=4)."
    gate 4 s_home_wan_paths  "Both TVs via tailscale0; UDM not; public IP unchanged."
    gate 5 s_home_wan_video  "Switch email; countdown from switch time; Enter only after 5 min while mode=tailscale."
    gate 6 s_home_wan_return "drill-clear; mode=normal via 10-ok (fail if dead-man force-normal); return email."
    gate 7 s_home_wan_done   "Cancel dead-man; still mode=normal."
    ;;
  exit-node)
    gate 1 s_ex_ssh     "If mode=normal: arm 25-min dead-man, set home-wan flag, wait ~3 min for primary exit. If already tailscale, continue."
    gate 2 s_ex_arm     "Refresh dead-man + home-wan flag (TTL ${MINUTES} min)."
    gate 3 s_ex_failover "Turn off primary exit Tailscale; expect backup exit from EXIT_NODES."
    gate 4 s_ex_restore "Turn primary exit Tailscale back on."
    gate 5 s_ex_return  "drill-clear; wait for mode=normal."
    gate 6 s_ex_done    "Cancel dead-man."
    ;;
  reboot)
    gate 1 s_rb_warn   "Optional: reboot drops VPN and her network for a few minutes."
    gate 2 s_rb_prep   "Reach mode=tailscale; arm dead-man."
    gate 3 s_rb_reboot "reboot; wait for SSH."
    gate 4 s_rb_boot   "mode=normal guard=ok; tv-failover.service active."
    gate 5 s_rb_rear   "Re-arm dead-man + flag (reboot cleared the timer); failover again."
    gate 6 s_rb_return "drill-clear; mode=normal."
    gate 7 s_rb_done   "Cancel dead-man."
    ;;
  vpn-only)
    gate 1 s_vo_ssh  "Need mode=normal guard=ok."
    gate 2 s_vo_arm  "drill-set --vpn-down only (home ISP stays up via flag)."
    gate 3 s_vo_watch "5 min stay normal; log not-home-wan; no switch; no cable/VPN changes."
    gate 4 s_vo_done "Clear flag; cancel dead-man."
    ;;
esac

print -r -- ""
print -r -- "Report written: ${REPORT}"
summary
print -r -- "$fg_bold[green]Drill ${DRILL} complete.$reset_color"
exit 0
