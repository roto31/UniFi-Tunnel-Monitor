#!/bin/zsh
# Install ip-rule guard + tailscale-unifi v3.3.13 (no exit node).
#   zsh mac/udm-install-tailscale.zsh [--config <file>]
emulate -L zsh
setopt pipe_fail
autoload -U colors && colors

TVFO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="${TVFO_ROOT}/config/site.env"
TS_PKG_VER="v3.3.13"
TS_INSTALL_URL="https://raw.githubusercontent.com/SierraSoftworks/tailscale-unifi/${TS_PKG_VER}/install.sh"
GUARD_PREF=5260
TS_TABLE=52

while [[ $# -gt 0 ]]; do
  case "$1" in
    --config) CONFIG="$2"; shift 2 ;;
    --help|-h) print -r -- "Usage: zsh $0 [--config <file>]"; exit 0 ;;
    *) print -r -- "Unknown arg: $1" >&2; exit 2 ;;
  esac
done

STAMP=$(date +%Y%m%d%H%M%S)
REPORT="$HOME/Downloads/udm-ts-install-${STAMP}.txt"
WORK=$(mktemp -d /tmp/tvfo-tsinst.XXXXXX) || exit 1
LOG=$WORK/step.log
UDM_BACKUP="/data/tv-failover/backup-${STAMP}"
MAC_BACKUP="$HOME/Downloads/udm-backup-${STAMP}"

STEPS=(
  "Prerequisites"
  "SSH to gateway"
  "Backup routing and Tailscale env"
  "Install guard unit"
  "Install tailscale-unifi ${TS_PKG_VER}"
  "TUN interface tailscale0"
  "tailscale up (login)"
  "Rule order vs guard"
  "Exit nodes visible"
  "Tunnel, internet, public IP unchanged"
  "SSH over Tailscale IP"
  "Disable key expiry reminder"
)

source "${TVFO_ROOT}/mac/lib/gates.zsh"
# shellcheck disable=SC1091
source "${TVFO_ROOT}/mac/lib/rule-order.sh"

UDM="" TUNNEL_PEER="" EXIT_NODES="" TAILSCALE_HOSTNAME=""
V30_CIDR="" VPN_IF=""
PRE_IP=""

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
  [[ -n "${V30_CIDR:-}" ]] || { print -r -- "Run the survey first (V30_CIDR empty)" >>$LOG; return 1; }
  [[ -n "${EXIT_NODES:-}" && "${EXIT_NODES}" != REPLACE_WITH_* ]] || { print -r -- "Set EXIT_NODES" >>$LOG; return 1; }
  if [[ -z "${TAILSCALE_HOSTNAME:-}" || "${TAILSCALE_HOSTNAME}" == REPLACE_WITH_* ]]; then
    print -r -- "Set TAILSCALE_HOSTNAME in ${CONFIG} (empty or placeholder)" >>$LOG
    return 1
  fi
  local primary_name backup_name
  primary_name="$(printf '%s' "${EXIT_NODE_NAMES:-}" | awk -F'|' '{print $1}' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
  backup_name="$(printf '%s' "${EXIT_NODE_NAMES:-}" | awk -F'|' '{print $2}' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
  [[ -n "${primary_name}" && "${primary_name}" != REPLACE_WITH_* ]] || primary_name="primary exit node"
  [[ -n "${backup_name}" && "${backup_name}" != REPLACE_WITH_* ]] || backup_name="backup exit node"
  tvfo_yes "Confirm: backup exit node (${backup_name}) is approved (tvOS 17+ if Apple TV, Tailscale ≥ 1.102.4, Use as exit node on)." || {
    print -r -- "Prerequisite 1 not confirmed" >>$LOG
    return 1
  }
  tvfo_yes "Confirm: primary exit node (${primary_name}) setup passed (approved, sleep off, restarts after power cut)." || {
    print -r -- "Prerequisite 2 not confirmed" >>$LOG
    return 1
  }
  DONE+=("prerequisites confirmed")
}

s_ssh() {
  load_site_env
  tvfo_ssh_setup "${UDM}"
  if ! remote true >>$LOG 2>&1; then
    print -r -- "SSH BatchMode to root@${UDM} failed" >>$LOG
    return 1
  fi
  DONE+=("SSH root@${UDM}")
}

s_backup() {
  remote "mkdir -p '${UDM_BACKUP}' && ip rule > '${UDM_BACKUP}/ip-rule.txt' && ip route show table all > '${UDM_BACKUP}/ip-route-all.txt' && iptables-save > '${UDM_BACKUP}/iptables-save.txt' && if test -f /data/tailscale/tailscale-env; then cp /data/tailscale/tailscale-env '${UDM_BACKUP}/tailscale-env'; fi && ls -la '${UDM_BACKUP}'" >>$LOG 2>&1 || return 1
  mkdir -p "${MAC_BACKUP}"
  scp -o ControlPath=$WORK/cm -o BatchMode=yes -r "root@${UDM}:${UDM_BACKUP}/." "${MAC_BACKUP}/" >>$LOG 2>&1 || return 1
  print -r -- "backup ${UDM_BACKUP} copied to ${MAC_BACKUP}" >>$LOG
  print -r -- "backup=${MAC_BACKUP}" >>"${REPORT}"
  DONE+=("backup ${MAC_BACKUP}")
}

s_guard() {
  remote "mkdir -p /data/tv-failover && chmod 700 /data/tv-failover" >>$LOG 2>&1 || return 1
  ask_copy "${TVFO_ROOT}/udm/common.sh" /data/tv-failover/common.sh >>$LOG 2>&1 || return 1
  ask_copy "${TVFO_ROOT}/udm/guard.sh" /data/tv-failover/guard.sh >>$LOG 2>&1 || return 1
  ask_copy "${TVFO_ROOT}/udm/start-tailscale-up.sh" /data/tv-failover/start-tailscale-up.sh >>$LOG 2>&1 || return 1
  ask_copy "${CONFIG}" /data/tv-failover/site.env >>$LOG 2>&1 || return 1
  ask_copy "${TVFO_ROOT}/udm/tv-failover-guard.service" /etc/systemd/system/tv-failover-guard.service >>$LOG 2>&1 || return 1
  remote "chmod 755 /data/tv-failover/common.sh /data/tv-failover/guard.sh /data/tv-failover/start-tailscale-up.sh && chmod 600 /data/tv-failover/site.env && systemctl daemon-reload && systemctl enable tv-failover-guard.service && systemctl start tv-failover-guard.service && /data/tv-failover/guard.sh check" >>$LOG 2>&1 || {
    print -r -- "guard unit or guard.sh check failed" >>$LOG
    return 1
  }
  DONE+=("guard unit enabled and check ok")
}

s_pkg() {
  remote "curl -sSLqf '${TS_INSTALL_URL}' | sh -s -- ${TS_PKG_VER}" >>$LOG 2>&1 || {
    print -r -- "tailscale-unifi ${TS_PKG_VER} install.sh failed" >>$LOG
    return 1
  }
  remote "if grep -q '^TAILSCALE_AUTOUPDATE=' /data/tailscale/tailscale-env 2>/dev/null; then sed -i.bak 's/^TAILSCALE_AUTOUPDATE=.*/TAILSCALE_AUTOUPDATE=\"false\"/' /data/tailscale/tailscale-env; else echo 'TAILSCALE_AUTOUPDATE=\"false\"' >> /data/tailscale/tailscale-env; fi && /data/tailscale/manage.sh install!" >>$LOG 2>&1 || {
    print -r -- "manage.sh install! or AUTOUPDATE=false failed" >>$LOG
    return 1
  }
  DONE+=("tailscale-unifi ${TS_PKG_VER}; AUTOUPDATE=false")
}

s_tun() {
  if remote "ip link show tailscale0" >>$LOG 2>&1; then
    DONE+=("tailscale0 present")
  else
    print -r -- "tailscale0 missing (userspace mode?). Need TUN." >>$LOG
    return 1
  fi
}

s_up() {
  load_site_env
  local flags="--reset --accept-routes=false --accept-dns=false --hostname=${TAILSCALE_HOSTNAME}"
  print -r -- "tailscale up ${flags} (never --accept-routes, never --advertise-exit-node)" >>$LOG
  # AuthURL from status --json. Do not pkill from this SSH string (it matches the wrapper).
  remote "/data/tv-failover/start-tailscale-up.sh ${flags}" >>$LOG 2>&1 || {
    print -r -- "start-tailscale-up.sh failed" >>$LOG
    return 1
  }
  print -r -- "Waiting up to 10 minutes for BackendState Running."
  local i=0 state="" url="" shown=0
  while (( i < 120 )); do
    remote "tailscale status --json" >$WORK/ts.json 2>>$LOG || true
    state="$(python3 -c 'import json,sys
d=json.load(open(sys.argv[1]))
print(d.get("BackendState") or "")
print(d.get("AuthURL") or "")' $WORK/ts.json 2>/dev/null || true)"
    url="$(print -r -- "${state}" | sed -n '2p')"
    state="$(print -r -- "${state}" | sed -n '1p')"
    print -r -- "BackendState=${state} AuthURL=${url}" >>$LOG
    if (( i % 3 == 0 )); then
      print -r -- "  still waiting (${i}/120) BackendState=${state:-unknown}"
    fi
    if [[ -n "${url}" && "${shown}" -eq 0 ]]; then
      print -r -- "Login URL: ${url}"
      print -r -- "login_url=${url}" >>"${REPORT}"
      shown=1
    fi
    [[ "${state}" == "Running" ]] && break
    sleep 5
    i=$((i + 1))
  done
  if [[ "${state}" != "Running" ]]; then
    print -r -- "BackendState never Running (got '${state}'). Repair: tailscale up --reset ${flags}" >>$LOG
    [[ -s $WORK/ts.json ]] && cat $WORK/ts.json >>$LOG
    return 1
  fi
  DONE+=("BackendState Running")
}

s_order() {
  remote "ip rule show" >$WORK/rules.txt 2>>$LOG || return 1
  print -r -- "---- ip rule show ----" >>"${REPORT}"
  cat $WORK/rules.txt >>"${REPORT}"
  local verdict
  verdict="$(check_ts_rule_order $WORK/rules.txt)" || true
  print -r -- "rule_order=${verdict}" >>$LOG
  print -r -- "rule_order=${verdict}" >>"${REPORT}"
  if [[ "${verdict}" != "ok" ]]; then
    print -r -- "${verdict}" >>$LOG
    return 1
  fi
  DONE+=("rule order ok (guard 5260/5280; tailnet-only below 5260; catch-all lookup 52 in (5260,5280))")
}

s_exits() {
  load_site_env
  remote "tailscale status --json" >$WORK/ts.json 2>>$LOG || return 1
  python3 - "${EXIT_NODES}" $WORK/ts.json >>$LOG <<'PY' || return 1
import json, sys
want = sys.argv[1].split()
data = json.load(open(sys.argv[2]))
peers = list((data.get("Peer") or {}).values())
self = data.get("Self") or {}
nodes = peers + ([self] if self else [])

def names(p):
    out = []
    for ip in p.get("TailscaleIPs") or []:
        out.append(ip.split("/")[0])
    hn = p.get("HostName") or ""
    dns = (p.get("DNSName") or "").rstrip(".")
    short = dns.split(".")[0] if dns else ""
    out.extend([hn, dns, short])
    return [x for x in out if x]

missing = []
for w in want:
    hit = None
    for p in nodes:
        if w in names(p):
            hit = p
            break
    if not hit:
        missing.append("%s: not in status" % w)
        continue
    if not hit.get("Online"):
        missing.append("%s: not Online" % w)
    if not hit.get("ExitNodeOption"):
        missing.append("%s: ExitNodeOption false" % w)
if missing:
    print("exit node problems: " + "; ".join(missing))
    sys.exit(1)
print("exit nodes ok: " + " ".join(want))
PY
  DONE+=("exit nodes online + ExitNodeOption")
}

s_unchanged() {
  load_site_env
  local peer="${TUNNEL_PEER:-}"
  [[ -n "${peer}" ]] || { print -r -- "TUNNEL_PEER empty" >>$LOG; return 1; }
  remote ping -c 2 -W 3 "${peer}" >>$LOG 2>&1 || { print -r -- "tunnel ping failed after install" >>$LOG; return 1; }
  remote "ping -c 2 -W 3 1.1.1.1 || ping -c 2 -W 3 8.8.8.8" >>$LOG 2>&1 || {
    print -r -- "internet ping failed after install" >>$LOG
    return 1
  }
  local now
  now="$(remote "curl -4 -fsS --max-time 10 https://api.ipify.org" 2>>$LOG)" || true
  print -r -- "public_ip_after=${now} public_ip_before=${PRE_IP}" >>$LOG
  if [[ -n "${PRE_IP}" && -n "${now}" && "${now}" != "${PRE_IP}" ]]; then
    print -r -- "UDM public IP changed (${PRE_IP} -> ${now})" >>$LOG
    return 1
  fi
  DONE+=("tunnel/internet/public IP unchanged")
}

s_ts_ssh() {
  local tsip
  tsip="$(remote "tailscale ip -4" 2>>$LOG | head -n 1)" || true
  print -r -- "udm_tailscale_ip=${tsip}" >>$LOG
  print -r -- "udm_tailscale_ip=${tsip}" >>"${REPORT}"
  [[ -n "${tsip}" ]] || { print -r -- "tailscale ip -4 empty" >>$LOG; return 1; }
  if ssh -o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new "root@${tsip}" true >>$LOG 2>&1; then
    DONE+=("SSH root@${tsip}")
  else
    print -r -- "SSH to Tailscale IP ${tsip} failed" >>$LOG
    return 1
  fi
}

s_expiry() {
  tvfo_yes "Disable key expiry for this gateway in the Tailscale admin console, then confirm." || {
    print -r -- "Key expiry reminder not acknowledged" >>$LOG
    return 1
  }
  DONE+=("key expiry reminder acknowledged")
}

mkdir -p "$HOME/Downloads"
: > "${REPORT}"
print -r -- "TV failover Tailscale install ${STAMP}" >>"${REPORT}"
print -r -- "config=${CONFIG}" >>"${REPORT}"

trap 'tvfo_ssh_cleanup; rm -rf $WORK' EXIT
trap 'exit 130' INT TERM

load_site_env || true
print -r -- "$fg_bold[cyan]TV failover: guard + Tailscale$reset_color"
print -r -- "Report: ${REPORT}"

gate 1 s_prereq "Fill config/site.env (survey first). Confirm both exit nodes by hand (plan Prerequisites)."
gate 2 s_ssh    "Add this Mac's SSH key to root on the gateway."

PRE_IP="$(remote "curl -4 -fsS --max-time 10 https://api.ipify.org" 2>/dev/null || true)"
print -r -- "public_ip_before=${PRE_IP}" >>"${REPORT}"

gate 3 s_backup "Need write access to /data/tv-failover and scp back to this Mac."
gate 4 s_guard  "Copy failed or systemd rejected the unit. Check /data/tv-failover and journalctl -u tv-failover-guard."
gate 5 s_pkg    "Install command: curl -sSLqf ${TS_INSTALL_URL} | sh -s -- ${TS_PKG_VER} then AUTOUPDATE=false and manage.sh install!"
gate 6 s_tun    "Need TUN mode. Confirm /dev/net/tun. Do not use userspace networking."
gate 7 s_up     "tailscale up --reset --accept-routes=false --accept-dns=false --hostname=<TAILSCALE_HOSTNAME>. Open the login URL; wait until BackendState is Running."
gate 8 s_order  "Guard 5260/5280 must exist. Rules with pref < 5260 that lookup 52 must be to 100.64.0.0/10 (or fd7a:115c:a1e0::/48). Catch-all lookup 52 (no to) must sit between 5260 and 5280. If not: /data/tv-failover/guard.sh down — stop and report."
gate 9 s_exits  "Approve both EXIT_NODES as exit nodes in the admin console; they must be online."
gate 10 s_unchanged "Install must not steal the UDM's default route. Review ip rule vs the backup in ~/Downloads/udm-backup-*."
gate 11 s_ts_ssh "From this Mac: ssh -o BatchMode=yes root@<udm Tailscale IP> true"
gate 12 s_expiry "Tailscale admin: disable key expiry for the UDM."

print -r -- ""
print -r -- "Report written: ${REPORT}"
summary
print -r -- "$fg_bold[green]Install complete (no exit node set).$reset_color"
exit 0
