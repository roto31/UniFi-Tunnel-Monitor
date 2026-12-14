#!/bin/zsh
# Read-only survey of the remote UniFi gateway for TV failover.
# Does not change the gateway. Run from the Mac:
#   zsh mac/udm-survey.zsh [--config <file>]
#
# Parsers can be sourced from bash tests:
#   SURVEY_LIB_ONLY=1 source mac/udm-survey.zsh

# -----------------------------------------------------------------------------
# Parsers (bash 3.2+ / zsh; no SSH)
# -----------------------------------------------------------------------------

_tvfo_ipv4_to_int() {
  local ip="${1%%/*}"
  local o1 o2 o3 o4
  if [[ -n "${ZSH_VERSION:-}" ]]; then
    local -a oct
    # zsh: split before arithmetic (emulate -L zsh does not word-split).
    oct=(${(s:.:)ip})
    o1="${oct[1]}"; o2="${oct[2]}"; o3="${oct[3]}"; o4="${oct[4]}"
  else
    o1="${ip%%.*}"; ip="${ip#*.}"
    o2="${ip%%.*}"; ip="${ip#*.}"
    o3="${ip%%.*}"; o4="${ip#*.}"
  fi
  echo $(( (o1 << 24) + (o2 << 16) + (o3 << 8) + o4 ))
}

_tvfo_network_cidr() {
  local addr="$1"
  local ip="${addr%%/*}"
  local pfx="${addr##*/}"
  local n mask
  if [[ "${pfx}" == "${addr}" || ! "${pfx}" =~ ^[0-9]+$ ]]; then
    pfx=24
  fi
  mask=$(( 0xFFFFFFFF << (32 - pfx) & 0xFFFFFFFF ))
  n=$(( $(_tvfo_ipv4_to_int "$ip") & mask ))
  printf '%d.%d.%d.%d/%s' $(( (n >> 24) & 255 )) $(( (n >> 16) & 255 )) $(( (n >> 8) & 255 )) $(( n & 255 )) "$pfx"
}

# parse_tv_vlan <ip-o-addr-file>  → IF CIDR GW
parse_tv_vlan() {
  local file="$1"
  local vlan="${TV_VLAN_ID:-30}"
  local br="br${vlan}"
  local line inet gw
  [[ -f "${file}" ]] || return 1
  line="$(awk -v br="${br}" '
    $2 == br {
      for (i = 1; i <= NF; i++) if ($i == "inet") { print $0; exit }
    }
  ' "${file}")"
  [[ -n "${line}" ]] || return 1
  inet="$(printf '%s\n' "${line}" | awk '{
    for (i = 1; i <= NF; i++) if ($i == "inet") { print $(i+1); exit }
  }')"
  [[ -n "${inet}" ]] || return 1
  gw="${inet%/*}"
  local cidr
  cidr="$(_tvfo_network_cidr "${inet}")" || return 1
  [[ -n "${br}" && -n "${cidr}" && -n "${gw}" ]] || return 1
  printf '%s %s %s\n' "${br}" "${cidr}" "${gw}"
}

# parse_vlan_dns <dnsmasq-dump-file> <gateway-ipv4>
# prints DNS IPv4; exit 0 if option 6 or gateway fallback; exit 1 if neither
parse_vlan_dns() {
  local file="$1" gw="$2" dns
  [[ -f "${file}" ]] || return 1
  dns="$(sed -n 's/.*[,=]6,\([0-9.]*\).*/\1/p' "${file}" | head -n 1)"
  if [[ -n "${dns}" ]]; then
    printf '%s\n' "${dns}"
    return 0
  fi
  if [[ -n "${gw}" ]]; then
    printf '%s\n' "${gw}"
    return 0
  fi
  return 1
}

# tm_has_writes <grep-output-file> — 0 if a WRITE command is present
tm_has_writes() {
  local file="$1"
  [[ -f "${file}" ]] || return 1
  grep -Eq 'ip[[:space:]]+rule[[:space:]]+(add|del)|ip[[:space:]]+route[[:space:]]+(add|del|replace|flush)|iptables[[:space:]].*[[:space:]]-[AIDRF]([[:space:]]|$)|iptables[[:space:]]+-[AIDRF]([[:space:]]|$)|ipset[[:space:]]+(add|del|flush)|tailscale' "${file}"
}

# parse_vpn_if <ip-o-addr-file> <tunnel-addr> → interface
parse_vpn_if() {
  local file="$1" addr="$2" ifc
  [[ -f "${file}" && -n "${addr}" ]] || return 1
  ifc="$(awk -v addr="${addr}" '
    / inet / {
      for (i = 1; i <= NF; i++) {
        if ($i == "inet" && ($(i+1) == addr || $(i+1) ~ ("^" addr "/"))) {
          print $2
          exit
        }
      }
    }
  ' "${file}")"
  [[ -n "${ifc}" ]] || return 1
  printf '%s\n' "${ifc}"
}

# parse_tunnel_peer <ip-o-addr-file> <vpn_if> → peer IPv4
parse_tunnel_peer() {
  local file="$1" iface="$2"
  [[ -f "${file}" && -n "${iface}" ]] || return 1
  local peer
  peer="$(awk -v iface="${iface}" '
    $2 == iface {
      for (i = 1; i <= NF; i++) if ($i == "peer") {
        split($(i+1), a, "/")
        print a[1]
        exit
      }
    }
  ' "${file}")"
  [[ -n "${peer}" ]] || return 1
  printf '%s\n' "${peer}"
}

# parse_tv_pref <ip-rule-file> <ip-route-all-file> <vpn_if> → integer
parse_tv_pref() {
  local rules="$1" routes="$2" vpn_if="$3"
  local line pref tbl lowest="" rest
  [[ -f "${rules}" && -f "${routes}" && -n "${vpn_if}" ]] || return 1
  while IFS= read -r line || [[ -n "${line}" ]]; do
    rest="${line%%:*}"
    pref="${rest}"
    [[ "${pref}" == "${line}" ]] && continue
    [[ "${pref}" =~ ^[0-9]+$ ]] || continue
    tbl="$(printf '%s\n' "${line}" | awk '{
      for (i = 1; i <= NF; i++) if ($i == "lookup") { print $(i+1); exit }
    }')"
    [[ -n "${tbl}" ]] || continue
    if awk -v vpn="${vpn_if}" -v tbl="${tbl}" '
      $1 == "default" {
        has_dev = 0; has_tbl = 0
        for (i = 1; i <= NF; i++) {
          if ($i == "dev" && $(i+1) == vpn) has_dev = 1
          if ($i == "table" && $(i+1) == tbl) has_tbl = 1
        }
        if (has_dev && has_tbl) found = 1
      }
      END { exit found ? 0 : 1 }
    ' "${routes}"; then
      if [[ -z "${lowest}" || "${pref}" -lt "${lowest}" ]]; then
        lowest="${pref}"
      fi
    fi
  done < "${rules}"
  [[ -n "${lowest}" ]] || return 1
  local cap=5200
  if [[ "${lowest}" -lt "${cap}" ]]; then
    cap="${lowest}"
  fi
  echo $(( cap - 1 ))
}

# check_compat <model> <firmware_detail> <has_tun 0|1>
# prints ok or unsupported: <reason> (exit 1); notice: lines to stdout
check_compat() {
  local model="${1:-}" fw="${2:-}" has_tun="${3:-0}"
  local lower
  lower="$(printf '%s' "${model}" | tr '[:upper:]' '[:lower:]')"

  if [[ "${lower}" == *security*gateway* || "${lower}" == *usg* ]]; then
    echo "unsupported: USG"; return 1
  fi
  if [[ "${lower}" == *cloud*key* || "${lower}" == *uck-g1* ]]; then
    echo "unsupported: Cloud Key Gen 1"; return 1
  fi
  if [[ "${lower}" == *travel*router* || "${lower}" == *utr* ]]; then
    echo "unsupported: UniFi Travel Router"; return 1
  fi
  if [[ "${lower}" == *network*video*recorder* || "${lower}" == *unvr* || "${lower}" == *unas* || "${lower}" == *next-gen*nvr* || "${lower}" == *next-gen*storage* ]]; then
    echo "unsupported: userspace-only device (NVR/NAS)"; return 1
  fi
  if [[ "${fw}" == 1.* ]]; then
    echo "unsupported: UniFi OS 1.x"
    return 1
  fi
  if [[ "${has_tun}" != "1" ]]; then
    echo "unsupported: TUN device missing (/dev/net/tun)"
    return 1
  fi
  if [[ "${lower}" == *cloud\ gateway* ]]; then
    echo "notice: Cloud Gateway TUN mode can be slow; after a confirmation test set TS_TUN_DISABLE_TCP_GRO=1 in /data/tailscale/tailscale-env"
    echo "notice: Site Magic traffic may bypass the UniFi firewall when Tailscale runs alongside it"
  fi
  echo "ok"
}

if [[ "${SURVEY_LIB_ONLY:-}" == "1" ]]; then
  return 0 2>/dev/null || exit 0
fi

# -----------------------------------------------------------------------------
# Survey (zsh, Mac)
# -----------------------------------------------------------------------------
emulate -L zsh
setopt pipe_fail
autoload -U colors && colors

TVFO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="${TVFO_ROOT}/config/site.env"
EXAMPLE="${TVFO_ROOT}/config/site.env.example"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --config) CONFIG="$2"; shift 2 ;;
    --help|-h)
      print -r -- "Usage: zsh $0 [--config <file>]"
      exit 0
      ;;
    *) print -r -- "Unknown arg: $1" >&2; exit 2 ;;
  esac
done

STAMP=$(date +%Y%m%d%H%M%S)
REPORT="$HOME/Downloads/udm-survey-${STAMP}.txt"
WORK=$(mktemp -d /tmp/tvfo-survey.XXXXXX) || exit 1
LOG=$WORK/step.log

STEPS=(
  "Mac checks"
  "SSH to gateway"
  "Model and firmware"
  "TUN device and compatibility"
  "TV VLAN interface"
  "VPN interface"
  "TV route preference"
  "Tunnel ping"
  "Internet ping"
  "Home DDNS / WAN ping"
  "Tunnel Monitor email helper"
  "VLAN IPv6"
  "VLAN DNS"
  "Tunnel Monitor self-heal read"
)

source "${TVFO_ROOT}/mac/lib/gates.zsh"

UDM=""
TV_VLAN_ID=30
HOME_DDNS=""
TUNNEL_PEER=""
V30_IF="" V30_CIDR="" V30_GW="" VPN_IF="" TV_PREF="" HAS_IPV6_V30=0
V30_DNS="" V30_DNS_REMOTE=0
DNS_FAILOVER_RESOLVER="1.1.1.1"

load_site_env() {
  [[ -f "${CONFIG}" ]] || return 0
  set -a
  # shellcheck disable=SC1090
  source "${CONFIG}"
  set +a
}

merge_key() {
  local key="$1" val="$2" tmp
  [[ -n "${val}" ]] || return 0
  mkdir -p "$(dirname "${CONFIG}")"
  [[ -f "${CONFIG}" ]] || { [[ -f "${EXAMPLE}" ]] && cp "${EXAMPLE}" "${CONFIG}"; touch "${CONFIG}"; }
  chmod 600 "${CONFIG}" 2>/dev/null || true
  if grep -qE "^${key}=(\"\"|)$" "${CONFIG}" 2>/dev/null; then
    tmp="$(mktemp "${TMPDIR:-/tmp}/tvfo-env.XXXXXX")"
    awk -v key="${key}" -v val="${val}" '
      $0 == key "=" || $0 == key "=\"\"" { print key "=\"" val "\""; next }
      { print }
    ' "${CONFIG}" > "${tmp}" && mv "${tmp}" "${CONFIG}"
    chmod 600 "${CONFIG}"
    return 0
  fi
  if grep -qE "^${key}=" "${CONFIG}" 2>/dev/null; then
    return 0
  fi
  printf '\n%s="%s"\n' "${key}" "${val}" >> "${CONFIG}"
}

remote() {
  "${SSH[@]}" "$@"
}

s_mac() {
  command -v ssh >/dev/null || { print -r -- "ssh missing" >>$LOG; return 1; }
  command -v ping >/dev/null || { print -r -- "ping missing" >>$LOG; return 1; }
  if [[ ! -f "${CONFIG}" ]]; then
    if [[ -f "${EXAMPLE}" ]]; then
      cp "${EXAMPLE}" "${CONFIG}"
      chmod 600 "${CONFIG}"
      print -r -- "Created ${CONFIG} from example. Fill UDM, EXIT_NODES, TEST_TV_IP, then re-run." >>$LOG
      DONE+=("Created ${CONFIG} from example — fill required keys")
      return 1
    fi
    print -r -- "Missing ${CONFIG} and ${EXAMPLE}" >>$LOG
    return 1
  fi
  load_site_env
  if [[ -z "${UDM:-}" || "${UDM}" == REPLACE_WITH_* ]]; then
    print -r -- "Set UDM in ${CONFIG}" >>$LOG
    return 1
  fi
  TV_VLAN_ID="${TV_VLAN_ID:-30}"
  DONE+=("Mac tools + config present")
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

s_model() {
  local model fw
  model="$(remote /usr/bin/ubnt-device-info model 2>>$LOG)" || true
  fw="$(remote /usr/bin/ubnt-device-info firmware_detail 2>>$LOG)" || true
  print -r -- "model=${model}" >>$LOG
  print -r -- "firmware_detail=${fw}" >>$LOG
  print -r -- "model=${model}" >>"${REPORT}"
  print -r -- "firmware_detail=${fw}" >>"${REPORT}"
  [[ -n "${model}" ]] || return 1
  DONE+=("model ${model} firmware ${fw}")
}

s_tun_compat() {
  local has_tun=0 model fw out
  if remote test -e /dev/net/tun >>$LOG 2>&1; then has_tun=1; fi
  print -r -- "has_tun=${has_tun}" >>$LOG
  model="$(remote /usr/bin/ubnt-device-info model 2>>$LOG)"
  fw="$(remote /usr/bin/ubnt-device-info firmware_detail 2>>$LOG)"
  out="$(check_compat "${model}" "${fw}" "${has_tun}")" || {
    print -r -- "${out}" >>$LOG
    return 1
  }
  print -r -- "${out}" >>$LOG
  print -r -- "${out}" >>"${REPORT}"
  print -r -- "${out}" | grep '^notice:' && true
  print -r -- "${out}" | grep -qx ok || return 1
  DONE+=("compat ok")
}

s_vlan() {
  remote "ip -o addr" >$WORK/addr.txt 2>>$LOG || return 1
  cat $WORK/addr.txt >>"${REPORT}"
  local parsed
  parsed="$(TV_VLAN_ID="${TV_VLAN_ID:-30}" parse_tv_vlan $WORK/addr.txt)" || {
    print -r -- "TV VLAN br${TV_VLAN_ID:-30} not found" >>$LOG
    return 1
  }
  V30_IF="${parsed%% *}"
  V30_GW="${parsed##* }"
  V30_CIDR="${parsed#* }"
  V30_CIDR="${V30_CIDR% *}"
  print -r -- "V30_IF=${V30_IF} V30_CIDR=${V30_CIDR} V30_GW=${V30_GW}" >>$LOG
  if [[ -z "${V30_IF}" || -z "${V30_CIDR}" || -z "${V30_GW}" ]]; then
    print -r -- "TV VLAN parse incomplete (need V30_IF, V30_CIDR, V30_GW)" >>$LOG
    return 1
  fi
  merge_key V30_IF "${V30_IF}"
  merge_key V30_CIDR "${V30_CIDR}"
  merge_key V30_GW "${V30_GW}"
  DONE+=("TV VLAN ${V30_IF} ${V30_CIDR} gw ${V30_GW}")
}

s_vpn() {
  load_site_env
  local taddr="${UDM_TUNNEL_ADDR:-}"
  if [[ -z "${taddr}" ]]; then
    print -r -- "Set UDM_TUNNEL_ADDR in ${CONFIG} (gateway tunnel IPv4)" >>$LOG
    return 1
  fi
  VPN_IF="$(parse_vpn_if $WORK/addr.txt "${taddr}")" || {
    print -r -- "No interface with inet ${taddr}" >>$LOG
    return 1
  }
  local peer
  peer="$(parse_tunnel_peer $WORK/addr.txt "${VPN_IF}")" || peer=""
  print -r -- "VPN_IF=${VPN_IF} TUNNEL_PEER=${peer}" >>$LOG
  merge_key VPN_IF "${VPN_IF}"
  [[ -n "${peer}" ]] && merge_key TUNNEL_PEER "${peer}"
  DONE+=("VPN ${VPN_IF}")
}

s_pref() {
  remote "ip rule" >$WORK/rule.txt 2>>$LOG || return 1
  remote "ip route show table all" >$WORK/route.txt 2>>$LOG || return 1
  cat $WORK/rule.txt >>"${REPORT}"
  cat $WORK/route.txt >>"${REPORT}"
  TV_PREF="$(parse_tv_pref $WORK/rule.txt $WORK/route.txt "${VPN_IF}")" || {
    print -r -- "Could not compute TV_PREF" >>$LOG
    return 1
  }
  print -r -- "TV_PREF=${TV_PREF}" >>$LOG
  merge_key TV_PREF "${TV_PREF}"
  DONE+=("TV_PREF=${TV_PREF}")
}

s_tunnel_ping() {
  load_site_env
  local peer="${TUNNEL_PEER:-}"
  [[ -n "${peer}" ]] || { print -r -- "TUNNEL_PEER empty" >>$LOG; return 1; }
  if remote ping -c 2 -W 3 "${peer}" >>$LOG 2>&1; then
    DONE+=("tunnel ping ${peer}")
  else
    print -r -- "tunnel ping ${peer} failed" >>$LOG
    return 1
  fi
}

s_inet() {
  if remote "ping -c 2 -W 3 1.1.1.1 || ping -c 2 -W 3 8.8.8.8" >>$LOG 2>&1; then
    DONE+=("internet ping ok")
  else
    print -r -- "1.1.1.1 and 8.8.8.8 failed" >>$LOG
    return 1
  fi
}

s_ddns() {
  load_site_env
  if [[ -z "${HOME_DDNS:-}" || "${HOME_DDNS}" == REPLACE_WITH_* ]]; then
    print -r -- "Set HOME_DDNS in ${CONFIG}" >>$LOG
    return 1
  fi
  local ip
  ip="$(remote "getent ahostsv4 ${HOME_DDNS} | awk '{print \$1; exit}'" 2>>$LOG)" || true
  print -r -- "HOME_DDNS=${HOME_DDNS} resolved=${ip}" >>$LOG
  print -r -- "HOME_DDNS=${HOME_DDNS} resolved=${ip}" >>"${REPORT}"
  [[ -n "${ip}" ]] || { print -r -- "DDNS did not resolve" >>$LOG; return 1; }
  if remote ping -c 2 -W 3 "${ip}" >>$LOG 2>&1; then
    DONE+=("home WAN ping ok")
  else
    print -r -- "home WAN ping failed (allow echo request External to Gateway if you want this check)" >>$LOG
    return 1
  fi
}

s_email() {
  if remote test -x /data/tunnel-monitor/send-email.sh >>$LOG 2>&1; then
    remote head -n 5 /data/tunnel-monitor/send-email.sh >>$LOG 2>&1 || true
    print -r -- "send-email.sh present — failover will email if SMTP is configured (never prints SMTP_PASSWORD)" >>$LOG
    DONE+=("email helper present")
  else
    print -r -- "No /data/tunnel-monitor/send-email.sh — log only" >>$LOG
    DONE+=("email helper absent (log only)")
  fi
}

s_ipv6() {
  local v6
  v6="$(remote "ip -6 -o addr show dev ${V30_IF}" 2>>$LOG)" || true
  print -r -- "${v6}" >>"${REPORT}"
  HAS_IPV6_V30=0
  if printf '%s\n' "${v6}" | grep -E 'inet6 ' | grep -v 'fe80:' | grep -q .; then
    HAS_IPV6_V30=1
  fi
  merge_key HAS_IPV6_V30 "${HAS_IPV6_V30}"
  if [[ "${HAS_IPV6_V30}" == "1" ]]; then
    print -r -- "WARNING: ${V30_IF} has global IPv6. Apple TVs can skip IPv4 VPN and failover. Turn IPv6 off for that one network in UniFi (Settings → Networks → that VLAN → IPv6). Survey does not change it." | tee -a $LOG
    DONE+=("IPv6 present on TV VLAN (warning)")
  else
    DONE+=("no global IPv6 on TV VLAN")
  fi
}

s_dns() {
  local dns dump="$WORK/dnsmasq.txt" used_fallback=0
  dns="$(remote "grep -hE 'dhcp-option' /run/dnsmasq.conf.d/* /run/dnsmasq*.conf /etc/dnsmasq.d/* /etc/dnsmasq.conf 2>/dev/null | head -n 80" 2>>$LOG)" || true
  print -r -- "${dns}" >"${dump}"
  {
    print -r -- "---- dnsmasq ----"
    if [[ -s "${dump}" ]]; then
      cat "${dump}"
    else
      print -r -- "(no dhcp-option lines)"
    fi
  } >>"${REPORT}"
  V30_DNS="$(parse_vlan_dns "${dump}" "")" || V30_DNS=""
  if [[ -n "${V30_DNS}" ]]; then
    print -r -- "V30_DNS from dhcp-option=6: ${V30_DNS}" >>$LOG
  elif [[ -n "${V30_GW}" ]]; then
    V30_DNS="${V30_GW}"
    used_fallback=1
    V30_DNS_REMOTE=0
    print -r -- "No option 6; V30_DNS=${V30_GW} (gateway) V30_DNS_REMOTE=0" >>$LOG
  else
    print -r -- "Could not determine VLAN DNS (no option 6 and no V30_GW)" >>$LOG
    return 2
  fi
  print -r -- "V30_DNS=${V30_DNS}" >>$LOG
  merge_key V30_DNS "${V30_DNS}"
  if [[ "${used_fallback}" != "1" ]]; then
    V30_DNS_REMOTE=0
    local rget
    rget="$(remote "ip route get ${V30_DNS} from ${V30_GW}" 2>>$LOG)" || true
    print -r -- "${rget}" >>"${REPORT}"
    if printf '%s\n' "${rget}" | grep -qw "dev ${VPN_IF}"; then
      V30_DNS_REMOTE=1
    fi
  fi
  merge_key V30_DNS_REMOTE "${V30_DNS_REMOTE}"
  merge_key DNS_FAILOVER_RESOLVER "${DNS_FAILOVER_RESOLVER:-1.1.1.1}"
  DONE+=("DNS ${V30_DNS} remote=${V30_DNS_REMOTE}")
}

s_monitor() {
  remote "ls -la /data/tunnel-monitor 2>/dev/null; echo '---'" >$WORK/mon.txt 2>>$LOG || true
  remote "grep -nE 'ip[[:space:]]+rule[[:space:]]+(add|del)|ip[[:space:]]+route[[:space:]]+(add|del|replace|flush)|iptables[[:space:]]+-[AIDRF]|ipset[[:space:]]+(add|del|flush)|tailscale' /data/tunnel-monitor/*.sh 2>/dev/null || true" >$WORK/writes.txt 2>>$LOG
  cat $WORK/mon.txt >>"${REPORT}"
  {
    print -r -- "Known (do not fail): heal.sh is IPsec-only and skips when OpenVPN is in use."
    print -r -- "Known (do not fail): spoke-policy-check.sh only reads (ip rule show, ip route show, iptables -S, ipset list/test) and writes only its policy-state file, so it is not affected by the failover rule."
    print -r -- "---- write-command grep ----"
    if [[ -s $WORK/writes.txt ]]; then cat $WORK/writes.txt; else print -r -- "(none)"; fi
  } >>"${REPORT}"
  cat $WORK/mon.txt >>$LOG
  cat $WORK/writes.txt >>$LOG
  if tm_has_writes $WORK/writes.txt; then
    print -r -- "Tunnel Monitor scripts contain write commands (ip rule/route, iptables, ipset, or tailscale). Survey did not edit them." >>$LOG
    return 1
  fi
  print -r -- "No write commands in /data/tunnel-monitor scripts." >>$LOG
  DONE+=("Tunnel Monitor read-only check")
}

mkdir -p "$HOME/Downloads"
: > "${REPORT}"
print -r -- "TV failover survey ${STAMP}" >>"${REPORT}"
print -r -- "config=${CONFIG}" >>"${REPORT}"

trap 'tvfo_ssh_cleanup; rm -rf $WORK' EXIT
trap 'exit 130' INT TERM

print -r -- "$fg_bold[cyan]TV failover survey$reset_color"
print -r -- "Report: ${REPORT}"

gate 1 s_mac    "Install ssh. Copy config/site.env.example to config/site.env and set UDM, TV_VLAN_ID, UDM_TUNNEL_ADDR, HOME_DDNS, EXIT_NODES, TEST_TV_IP."
gate 2 s_ssh    "Add this Mac's SSH key to root on the gateway. Test: ssh -o BatchMode=yes root@<UDM> true"
gate 3 s_model  "Confirm /usr/bin/ubnt-device-info exists (UniFi OS 2.x+)."
gate 4 s_tun_compat "Unsupported gateway, UniFi OS 1.x, or missing /dev/net/tun. See tailscale-unifi README. Do not continue."
gate 5 s_vlan   "Set TV_VLAN_ID to the UniFi VLAN id whose bridge is br<id>."
gate 6 s_vpn    "Set UDM_TUNNEL_ADDR to the gateway's OpenVPN tunnel IPv4 (the address on tun/vti)."
gate 7 s_pref   "Need a UniFi ip rule whose table defaults via the VPN interface."
gate 8 s_tunnel_ping "Bring the site-to-site VPN up; TUNNEL_PEER is the far end of that tunnel."
gate 9 s_inet   "Gateway WAN must reach 1.1.1.1 or 8.8.8.8."
gate 10 s_ddns  "Set HOME_DDNS. Allow IPv4 echo request External to Gateway on the home WAN if ping is blocked."
gate 11 s_email "Optional. Install Tunnel Monitor on the gateway for email; otherwise log only."
gate 12 s_ipv6  "Warning only if IPv6 is on. Turn IPv6 off for the TV network in UniFi if you want failover to cover streaming."
gate 13 s_dns   "Could not read DHCP DNS for the TV VLAN (dnsmasq). Continue after checking UniFi DHCP."
gate 14 s_monitor "Read the report. If Tunnel Monitor would fight Tailscale routes, decide before Task 3. Survey never edits it."

merge_key UDM "${UDM}"
merge_key TV_VLAN_ID "${TV_VLAN_ID}"

print -r -- ""
print -r -- "Report written: ${REPORT}"
summary
print -r -- "$fg_bold[green]Survey complete (read-only).$reset_color"
exit 0
