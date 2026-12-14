#!/bin/zsh
# One-TV routing proof. Arms a 5-minute dead-man that force-normals.
#   zsh mac/udm-route-test.zsh [--tv <ip>] [--minutes 5] [--config <file>]
emulate -L zsh
setopt pipe_fail
autoload -U colors && colors

TVFO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="${TVFO_ROOT}/config/site.env"
TV_IP=""
MINUTES=5

while [[ $# -gt 0 ]]; do
  case "$1" in
    --config) CONFIG="$2"; shift 2 ;;
    --tv) TV_IP="$2"; shift 2 ;;
    --minutes) MINUTES="$2"; shift 2 ;;
    --help|-h)
      print -r -- "Usage: zsh $0 [--tv <ip>] [--minutes 5] [--config <file>]"
      exit 0
      ;;
    *) print -r -- "Unknown arg: $1" >&2; exit 2 ;;
  esac
done

STAMP=$(date +%Y%m%d%H%M%S)
REPORT="$HOME/Downloads/udm-route-test-${STAMP}.txt"
WORK=$(mktemp -d /tmp/tvfo-routetest.XXXXXX) || exit 1
LOG=$WORK/step.log
NEED_CLEAR=0
NEED_DEADMAN=0
PRE_IP=""
PICK=""
MASQ_BEFORE=""
DNS_BASELINE_OK=1

STEPS=(
  "SSH and guard check"
  "Copy failover.sh"
  "Arm dead-man timer"
  "Record UDM public IP and DNS baseline"
  "apply exit node for TV 1 only"
  "TV 1 via tailscale0; other TV not"
  "UDM default path unchanged"
  "Tunnel ping and DNS"
  "Play video on the TV 1"
  "clear and restore baseline"
  "Cancel dead-man"
)

source "${TVFO_ROOT}/mac/lib/gates.zsh"
# shellcheck disable=SC1091
source "${TVFO_ROOT}/mac/lib/route-test-helpers.zsh"

UDM="" TUNNEL_PEER="" EXIT_NODES=""
V30_IF="" V30_CIDR="" V30_GW="" V30_DNS="" V30_DNS_REMOTE="" TEST_TV_IP="" OTHER_TV_IP=""

load_site_env() {
  [[ -f "${CONFIG}" ]] || return 1
  set -a
  # shellcheck disable=SC1090
  source "${CONFIG}"
  set +a
}

remote() { "${SSH[@]}" "$@"; }

ask_copy() {
  local src="$1" dest="$2"
  scp -o ControlPath=$WORK/cm -o BatchMode=yes -o StrictHostKeyChecking=accept-new \
    "${src}" "root@${UDM}:${dest}"
}

cancel_deadman() {
  (( NEED_DEADMAN )) || return 0
  remote "systemctl stop tv-failover-deadman.timer tv-failover-deadman.service 2>/dev/null; systemctl reset-failed tv-failover-deadman.service tv-failover-deadman.timer 2>/dev/null; true" >>$LOG 2>&1 || true
  print -r -- "deadman_cancelled=1" >>"${REPORT}"
  print -r -- "deadman cancelled (stop tv-failover-deadman.timer and .service)" >>$LOG
  NEED_DEADMAN=0
}

undo_apply() {
  if (( NEED_CLEAR )); then
    print -r -- "$fg_bold[yellow]Failure after apply — running failover.sh clear$reset_color"
    remote /data/tv-failover/failover.sh clear >>$LOG 2>&1 || true
    print -r -- "failure_clear=1" >>"${REPORT}"
    NEED_CLEAR=0
  fi
  if (( NEED_DEADMAN )); then
    print -r -- "$fg_bold[yellow]Failure path — stopping tv-failover-deadman timer/service$reset_color"
    cancel_deadman
  fi
}

cleanup() {
  undo_apply
  tvfo_ssh_cleanup
  rm -rf $WORK
}

# dig @127.0.0.1 — exit 0 and non-empty +short means upstream resolve works.
udm_dig_loopback() {
  remote "command -v dig >/dev/null && dig @127.0.0.1 example.com +time=3 +tries=1 +short" 2>>$LOG
}

first_healthy_exit() {
  local n st
  for n in ${(z)EXIT_NODES}; do
    [[ -n "${n}" && "${n}" != REPLACE_WITH_* ]] || continue
    remote "tailscale ping -c 1 --timeout 5 ${n}" >>$LOG 2>&1 || true
    st="$(remote "tailscale status --json" 2>>$LOG)" || continue
    print -r -- "${st}" >$WORK/ts.json
    if python3 -c '
import json,sys
want=sys.argv[1]
d=json.load(open(sys.argv[2]))
self=d.get("Self") or {}
ips=self.get("TailscaleIPs") or []
if want in ips and (d.get("BackendState")=="Running"):
    sys.exit(0)
for p in (d.get("Peer") or {}).values():
    ips=p.get("TailscaleIPs") or []
    online=p.get("Online")
    opt=p.get("ExitNodeOption")
    if want in ips and online and opt:
        sys.exit(0)
sys.exit(1)
' "${n}" $WORK/ts.json 2>>$LOG; then
      print -r -- "${n}"
      return 0
    fi
  done
  return 1
}

masq_pkts() {
  remote "iptables -t nat -L POSTROUTING -v -n -x 2>/dev/null | grep -F 'tv-failover' | awk '{print \$1; exit}'" 2>>$LOG
}

s_ssh() {
  load_site_env || { print -r -- "Missing ${CONFIG}" >>$LOG; return 1; }
  [[ -n "${UDM:-}" && "${UDM}" != REPLACE_WITH_* ]] || { print -r -- "Set UDM" >>$LOG; return 1; }
  [[ -n "${V30_IF:-}" && -n "${V30_CIDR:-}" && -n "${TV_PREF:-}" ]] || {
    print -r -- "Run the survey first (V30_IF/V30_CIDR/TV_PREF empty)" >>$LOG
    return 1
  }
  [[ -n "${EXIT_NODES:-}" && "${EXIT_NODES}" != REPLACE_WITH_* ]] || {
    print -r -- "Set EXIT_NODES" >>$LOG
    return 1
  }
  [[ "${MINUTES}" == <-> ]] || { print -r -- "minutes must be an integer" >>$LOG; return 1; }
  (( MINUTES >= 1 && MINUTES <= 60 )) || { print -r -- "minutes out of range" >>$LOG; return 1; }
  [[ -z "${TV_IP}" ]] && TV_IP="${TEST_TV_IP:-}"
  [[ -n "${TV_IP}" && "${TV_IP}" != REPLACE_WITH_* ]] || {
    print -r -- "Set --tv or TEST_TV_IP" >>$LOG
    return 1
  }
  [[ -n "${OTHER_TV_IP:-}" && "${OTHER_TV_IP}" != REPLACE_WITH_* ]] || {
    print -r -- "Set OTHER_TV_IP (Apple TV that must stay off Tailscale)" >>$LOG
    return 1
  }
  tvfo_ssh_setup "${UDM}"
  if ! remote true >>$LOG 2>&1; then
    print -r -- "SSH BatchMode to root@${UDM} failed" >>$LOG
    return 1
  fi
  remote "/data/tv-failover/guard.sh check" >>$LOG 2>&1 || {
    print -r -- "guard.sh check failed" >>$LOG
    return 1
  }
  DONE+=("SSH + guard check ok; tv=${TV_IP} minutes=${MINUTES}")
}

s_copy() {
  remote "mkdir -p /data/tv-failover && chmod 700 /data/tv-failover" >>$LOG 2>&1 || return 1
  ask_copy "${TVFO_ROOT}/udm/common.sh" /data/tv-failover/common.sh >>$LOG 2>&1 || return 1
  ask_copy "${TVFO_ROOT}/udm/guard.sh" /data/tv-failover/guard.sh >>$LOG 2>&1 || return 1
  ask_copy "${TVFO_ROOT}/udm/failover.sh" /data/tv-failover/failover.sh >>$LOG 2>&1 || return 1
  ask_copy "${CONFIG}" /data/tv-failover/site.env >>$LOG 2>&1 || return 1
  remote "chmod 755 /data/tv-failover/failover.sh /data/tv-failover/common.sh /data/tv-failover/guard.sh && chmod 600 /data/tv-failover/site.env && bash -n /data/tv-failover/failover.sh && /data/tv-failover/failover.sh status" >>$LOG 2>&1 || {
    print -r -- "copy or bash -n / status failed" >>$LOG
    return 1
  }
  DONE+=("failover.sh on /data/tv-failover")
}

s_deadman() {
  remote "systemctl stop tv-failover-deadman.timer tv-failover-deadman.service 2>/dev/null; systemctl reset-failed tv-failover-deadman.service tv-failover-deadman.timer 2>/dev/null; true" >>$LOG 2>&1
  remote "systemd-run --unit=tv-failover-deadman --on-active=${MINUTES}min /data/tv-failover/failover.sh force-normal" >>$LOG 2>&1 || {
    print -r -- "systemd-run dead-man failed" >>$LOG
    return 1
  }
  print -r -- "deadman=${MINUTES}min unit=tv-failover-deadman" >>"${REPORT}"
  NEED_DEADMAN=1
  DONE+=("dead-man force-normal in ${MINUTES} min")
}

s_pubip() {
  PRE_IP="$(remote "curl -4 -fsS --max-time 10 https://api.ipify.org" 2>>$LOG)" || true
  print -r -- "public_ip_before=${PRE_IP}" >>$LOG
  print -r -- "public_ip_before=${PRE_IP}" >>"${REPORT}"
  [[ -n "${PRE_IP}" ]] || { print -r -- "Could not read UDM public IP" >>$LOG; return 1; }
  local dig_out dig_rc=0
  dig_out="$(udm_dig_loopback)" || dig_rc=$?
  print -r -- "dns_baseline_rc=${dig_rc} dns_baseline=${dig_out}" >>$LOG
  print -r -- "dns_baseline_rc=${dig_rc} dns_baseline=${dig_out}" >>"${REPORT}"
  if [[ "${dig_rc}" -eq 0 && -n "${dig_out}" ]]; then
    DNS_BASELINE_OK=0
  else
    DNS_BASELINE_OK=1
  fi
  local verdict
  verdict="$(dns_baseline_verdict "${DNS_BASELINE_OK}")" || {
    print -r -- "${verdict}" >>$LOG
    print -r -- "${verdict}"
    return 1
  }
  DONE+=("UDM public IP recorded; dig @127.0.0.1 baseline ok")
}

s_apply() {
  load_site_env
  PICK="$(first_healthy_exit)" || {
    print -r -- "No healthy EXIT_NODES entry (need Online + ExitNodeOption)" >>$LOG
    return 1
  }
  print -r -- "picked_exit=${PICK} src=${TV_IP}/32" >>$LOG
  print -r -- "picked_exit=${PICK}" >>"${REPORT}"
  print -r -- "scope=only ${TV_IP}/32 (TV 1). Pref 5265 from ${V30_CIDR} goto 5280 keeps every other VLAN host off table 52, including ${OTHER_TV_IP}." >>"${REPORT}"
  print -r -- "Only the TV 1 (${TV_IP}) moves. ${OTHER_TV_IP} stays on the VPN."
  remote "/data/tv-failover/failover.sh apply '${PICK}' '${TV_IP}/32'" >>$LOG 2>&1 || {
    print -r -- "apply failed" >>$LOG
    return 1
  }
  NEED_CLEAR=1
  MASQ_BEFORE="$(masq_pkts)"
  print -r -- "masq_pkts_before=${MASQ_BEFORE}" >>$LOG
  DONE+=("apply ${PICK} from ${TV_IP}/32")
}

s_tv_path() {
  local out
  out="$(remote "ip -4 route get 1.1.1.1 from ${TV_IP} iif ${V30_IF}" 2>>$LOG)" || {
    print -r -- "ip route get from TV failed" >>$LOG
    return 1
  }
  print -r -- "${out}" >>$LOG
  print -r -- "route_get_tv=${out}" >>"${REPORT}"
  print -r -- "${out}" | grep -q "dev tailscale0" || {
    print -r -- "TV 1 path does not use tailscale0" >>$LOG
    return 1
  }
  local other
  other="$(remote "ip -4 route get 1.1.1.1 from ${OTHER_TV_IP} iif ${V30_IF}" 2>>$LOG)" || {
    print -r -- "ip route get from ${OTHER_TV_IP} failed" >>$LOG
    return 1
  }
  print -r -- "${other}" >>$LOG
  print -r -- "route_get_other=${other}" >>"${REPORT}"
  if print -r -- "${other}" | grep -q "dev tailscale0"; then
    print -r -- "${OTHER_TV_IP} uses tailscale0; only ${TV_IP} may move" >>$LOG
    return 1
  fi
  DONE+=("only ${TV_IP} via tailscale0; ${OTHER_TV_IP} stays off it")
}

s_udm_path() {
  local out now
  out="$(remote "ip -4 route get 1.1.1.1" 2>>$LOG)" || {
    print -r -- "ip route get (UDM) failed" >>$LOG
    return 1
  }
  print -r -- "${out}" >>$LOG
  print -r -- "route_get_udm=${out}" >>"${REPORT}"
  if print -r -- "${out}" | grep -q "dev tailscale0"; then
    print -r -- "UDM default path uses tailscale0 (guard failed)" >>$LOG
    return 1
  fi
  now="$(remote "curl -4 -fsS --max-time 10 https://api.ipify.org" 2>>$LOG)" || true
  print -r -- "public_ip_during=${now} public_ip_before=${PRE_IP}" >>$LOG
  if [[ -n "${PRE_IP}" && -n "${now}" && "${now}" != "${PRE_IP}" ]]; then
    print -r -- "UDM public IP changed (${PRE_IP} -> ${now})" >>$LOG
    return 1
  fi
  DONE+=("UDM path and public IP unchanged")
}

s_tunnel_dns() {
  load_site_env
  local peer="${TUNNEL_PEER:-}"
  [[ -n "${peer}" ]] || { print -r -- "TUNNEL_PEER empty" >>$LOG; return 1; }
  remote ping -c 2 -W 3 "${peer}" >>$LOG 2>&1 || {
    print -r -- "tunnel ping failed during apply" >>$LOG
    return 1
  }
  local dig_out dig_rc=0 after_ok=1
  dig_out="$(udm_dig_loopback)" || dig_rc=$?
  print -r -- "dns_after_rc=${dig_rc} dns_after=${dig_out}" >>$LOG
  print -r -- "dns_after_rc=${dig_rc} dns_after=${dig_out}" >>"${REPORT}"
  if [[ "${dig_rc}" -eq 0 && -n "${dig_out}" ]]; then
    after_ok=0
  fi
  local verdict
  verdict="$(dns_after_verdict "${DNS_BASELINE_OK}" "${after_ok}")" || {
    print -r -- "${verdict}" >>$LOG
    return 1
  }
  DONE+=("tunnel ping + dig @127.0.0.1 still ok")
}

s_video() {
  print -r -- ""
  print -r -- "$fg_bold[cyan]Only the TV 1 (${TV_IP}) is on the exit node. Play a video on it for 2+ minutes, then press Enter.$reset_color"
  local a
  read -r a
  local after
  after="$(masq_pkts)"
  print -r -- "masq_pkts_before=${MASQ_BEFORE} masq_pkts_after=${after}" >>$LOG
  print -r -- "masq_pkts_before=${MASQ_BEFORE} masq_pkts_after=${after}" >>"${REPORT}"
  if [[ -z "${after}" || "${after}" == "0" ]]; then
    print -r -- "MASQUERADE packet counter empty or zero" >>$LOG
    return 1
  fi
  if [[ -n "${MASQ_BEFORE}" && "${MASQ_BEFORE}" == <-> && "${after}" == <-> ]]; then
    if (( after <= MASQ_BEFORE )); then
      print -r -- "MASQUERADE packets did not increase" >>$LOG
      return 1
    fi
  fi
  remote "tailscale status" >$WORK/ts.stat 2>>$LOG || true
  cat $WORK/ts.stat >>$LOG
  grep -F "${PICK}" $WORK/ts.stat >>$LOG || {
    print -r -- "tailscale status missing exit ${PICK}" >>$LOG
    return 1
  }
  if grep -Fi "${PICK}" $WORK/ts.stat | grep -Eiq 'offline|logged out'; then
    print -r -- "exit node looks offline" >>$LOG
    return 1
  fi
  DONE+=("MASQUERADE increased; status shows ${PICK}")
}

s_clear() {
  remote "/data/tv-failover/failover.sh clear" >>$LOG 2>&1 || {
    print -r -- "clear failed" >>$LOG
    return 1
  }
  NEED_CLEAR=0
  local out now
  out="$(remote "ip -4 route get 1.1.1.1 from ${TV_IP} iif ${V30_IF}" 2>>$LOG)" || true
  print -r -- "route_get_tv_after=${out}" >>$LOG
  if print -r -- "${out}" | grep -q "dev tailscale0"; then
    print -r -- "TV path still tailscale0 after clear" >>$LOG
    return 1
  fi
  out="$(remote "ip -4 route get 1.1.1.1" 2>>$LOG)" || true
  print -r -- "route_get_udm_after=${out}" >>$LOG
  if print -r -- "${out}" | grep -q "dev tailscale0"; then
    print -r -- "UDM path uses tailscale0 after clear" >>$LOG
    return 1
  fi
  now="$(remote "curl -4 -fsS --max-time 10 https://api.ipify.org" 2>>$LOG)" || true
  print -r -- "public_ip_after=${now} public_ip_before=${PRE_IP}" >>$LOG
  if [[ -n "${PRE_IP}" && -n "${now}" && "${now}" != "${PRE_IP}" ]]; then
    print -r -- "UDM public IP changed after clear (${PRE_IP} -> ${now})" >>$LOG
    return 1
  fi
  DONE+=("cleared; routes and public IP back to baseline")
}

s_cancel() {
  cancel_deadman
  DONE+=("dead-man cancelled")
}

mkdir -p "$HOME/Downloads"
: > "${REPORT}"
print -r -- "TV failover route test ${STAMP}" >>"${REPORT}"
print -r -- "config=${CONFIG}" >>"${REPORT}"

trap cleanup EXIT
trap 'exit 130' INT TERM

load_site_env || true
print -r -- "$fg_bold[cyan]TV failover: one-TV route test$reset_color"
print -r -- "Report: ${REPORT}"
print -r -- "Dead-man: ${MINUTES} minutes → force-normal (unsets the exit node and deletes prefs ${TV_PREF:-5199} and 5265)"
print -r -- "Only the TV 1 moves. The other Apple TV stays on the VPN."

gate 1 s_ssh     "SSH key on root; /data/tv-failover/guard.sh check must pass (Task 2 install)."
gate 2 s_copy    "Need write to /data/tv-failover. Copy failover.sh common.sh guard.sh site.env."
gate 3 s_deadman "systemd-run --unit=tv-failover-deadman --on-active=${MINUTES}min /data/tv-failover/failover.sh force-normal"
gate 4 s_pubip   "UDM must reach https://api.ipify.org over IPv4. dig @127.0.0.1 example.com must work before apply (dnsmasq will not answer -b V30_GW)."
gate 5 s_apply   "Need a healthy EXIT_NODES peer (Online + ExitNodeOption). Guard must stay up. This step moves only the TV 1 (/32)."

# Failures after apply: EXIT trap runs clear and stops the dead-man.
gate 6 s_tv_path    "ip route get 1.1.1.1 from TEST_TV_IP iif V30_IF must show dev tailscale0. The same lookup from OTHER_TV_IP must not. Either miss runs clear + cancels dead-man."
gate 7 s_udm_path   "UDM itself must not use tailscale0; public IP must match step 4. Guard 5260/5270/5280 layout."
gate 8 s_tunnel_dns "Tunnel peer ping; dig @127.0.0.1 example.com +short again. FAIL only if the step-4 baseline passed and this dig fails."
gate 9 s_video      "Play 2+ minutes on the TV 1 only. MASQUERADE pkts for that /32 must rise; tailscale status must list the exit node."
gate 10 s_clear     "failover.sh clear; TV and UDM routes plus public IP must match the step-4 baseline."
gate 11 s_cancel    "systemctl stop tv-failover-deadman.timer (also runs on any failure after the timer was armed)."

print -r -- ""
print -r -- "Report written: ${REPORT}"
summary
print -r -- "$fg_bold[green]Route test complete. If gates 6, 7 or 9 failed, do not start Task 4.$reset_color"
exit 0
