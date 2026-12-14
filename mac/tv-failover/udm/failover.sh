#!/usr/bin/env bash
# apply | clear | force-normal | status | decide | once | run
# Task 3 routing + Task 4 daemon. bash, set -u, no colors.
set -u

SELF="$(cd "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
. "${SELF}/common.sh"

COMMENT="tv-failover"
RP_KEY="net.ipv4.conf.tailscale0.rp_filter"
DRY_RUN=0
EMAIL_HELPER="${EMAIL_HELPER:-/data/tunnel-monitor/send-email.sh}"
EMAIL_TZ="${EMAIL_TZ:-America/Chicago}"

_state_get() {
  local k="$1"
  [[ -f "${TVFO_STATE}" ]] || return 0
  grep "^${k}=" "${TVFO_STATE}" 2>/dev/null | tail -n 1 | cut -d= -f2-
}

_state_set() {
  local k="$1" v="$2" tmp
  mkdir -p "$(dirname "${TVFO_STATE}")"
  touch "${TVFO_STATE}"
  tmp="$(mktemp)"
  grep -v "^${k}=" "${TVFO_STATE}" > "${tmp}" || true
  printf '%s=%s\n' "${k}" "${v}" >> "${tmp}"
  mv "${tmp}" "${TVFO_STATE}"
}

_ipt_add() {
  local table="$1" chain="$2"
  shift 2
  if iptables -t "${table}" -C "${chain}" "$@" 2>/dev/null; then
    return 0
  fi
  iptables -t "${table}" -I "${chain}" 1 "$@"
}

_ipt_del_comment() {
  local table="$1" chain="$2" spec
  while spec="$(iptables -t "${table}" -S "${chain}" 2>/dev/null | grep "comment ${COMMENT}" | head -n 1)"; do
    [[ -n "${spec}" ]] || break
    spec="${spec#-A ${chain} }"
    # shellcheck disable=SC2086
    iptables -t "${table}" -D "${chain}" ${spec} 2>/dev/null || break
  done
}

_flush_conntrack() {
  local cidr="$1"
  if ! command -v conntrack >/dev/null 2>&1; then
    log "conntrack missing; skip flush ${cidr}"
    return 0
  fi
  conntrack -D -s "${cidr}" >/dev/null 2>&1 || true
}

_host_only() {
  local s="$1"
  printf '%s' "${s%%/*}"
}

_rule_add_from() {
  local pref="$1" from="$2"
  shift 2
  if ip -4 rule show pref "${pref}" 2>/dev/null | grep -q "from ${from}"; then
    return 0
  fi
  ip -4 rule add pref "${pref}" from "${from}" "$@"
}

_rule_del_pref() {
  local pref="$1" n=0
  while ip -4 rule show pref "${pref}" 2>/dev/null | grep -q .; do
    ip -4 rule del pref "${pref}" 2>/dev/null || break
    n=$((n + 1))
    [[ "${n}" -lt 10 ]] || break
  done
}

_send_email() {
  local subj="$1" body="$2"
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    log "dry-run email: ${subj}"
    return 0
  fi
  if [[ ! -x "${EMAIL_HELPER}" ]]; then
    log "email helper missing; skip: ${subj}"
    return 0
  fi
  "${EMAIL_HELPER}" "${subj}" "${body}" >/dev/null 2>&1 || log "email failed: ${subj}"
}

# Friendly name from EXIT_NODE_NAMES (pipe-separated, same order as EXIT_NODES). Falls back to IP/id.
_exit_friendly() {
  local want="$1" i=0 n name=""
  local names_raw="${EXIT_NODE_NAMES:-}"
  # shellcheck disable=SC2086
  for n in ${EXIT_NODES:-}; do
    [[ -n "${n}" && "${n}" != REPLACE_WITH_* ]] || { i=$((i + 1)); continue; }
    if [[ "${n}" == "${want}" ]]; then
      name="$(printf '%s' "${names_raw}" | awk -F'|' -v idx="$((i + 1))" '{print $idx}' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
      if [[ -n "${name}" && "${name}" != REPLACE_WITH_* ]]; then
        printf '%s' "${name}"
        return 0
      fi
      break
    fi
    i=$((i + 1))
  done
  printf '%s' "${want}"
}

# "Name1 and Name2" (or EXIT_NODES ids) for blocked-email guidance.
_exit_names_joined() {
  local names_raw="${EXIT_NODE_NAMES:-}" out="" piece="" n oldifs
  if [[ -n "${names_raw}" && "${names_raw}" != REPLACE_WITH_* ]]; then
    oldifs="${IFS}"
    IFS='|'
    # shellcheck disable=SC2086
    set -- ${names_raw}
    IFS="${oldifs}"
    for piece in "$@"; do
      piece="$(printf '%s' "${piece}" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
      [[ -n "${piece}" && "${piece}" != REPLACE_WITH_* ]] || continue
      if [[ -z "${out}" ]]; then
        out="${piece}"
      else
        out="${out} and ${piece}"
      fi
    done
  fi
  if [[ -n "${out}" ]]; then
    printf '%s' "${out}"
    return 0
  fi
  # shellcheck disable=SC2086
  for n in ${EXIT_NODES:-}; do
    [[ -n "${n}" && "${n}" != REPLACE_WITH_* ]] || continue
    if [[ -z "${out}" ]]; then
      out="${n}"
    else
      out="${out} and ${n}"
    fi
  done
  if [[ -n "${out}" ]]; then
    printf '%s' "${out}"
  else
    printf '%s' "the configured exit nodes"
  fi
}

_fmt_local_time() {
  if [[ -n "${TVFO_EMAIL_TIME:-}" ]]; then
    printf '%s' "${TVFO_EMAIL_TIME}"
    return 0
  fi
  local raw
  raw="$(TZ="${EMAIL_TZ}" date '+%a %b %d, %I:%M %p %Z' 2>/dev/null)" || raw="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  # Drop leading zeros on day and hour ("04:22" → "4:22", " 08," → " 8,").
  printf '%s' "${raw}" | sed -E 's/, 0([0-9]),/, \1,/; s/ 0([0-9]:)/ \1/'
}

_reason_plain() {
  local reason="$1" oks="${2:-}"
  case "${reason}" in
    home-wan-down) printf '%s' "The home end of the VPN (home ISP) isn't answering, so the VPN is down" ;;
    vpn-down) printf '%s' "The site-to-site VPN is down" ;;
    vpn-back|recovered)
      if [[ -n "${oks}" ]]; then
        printf 'The VPN is back and passed %s checks in a row' "${oks}"
      else
        printf '%s' "The VPN is back and passed enough checks in a row"
      fi
      ;;
    exit-lost) printf '%s' "Every Tailscale exit node stopped answering" ;;
    no-exit-node) printf '%s' "No Tailscale exit node was online and answering" ;;
    *) printf '%s' "${reason}" ;;
  esac
}

_email_drill_active() {
  _drill_load 2>/dev/null
}

_email_subject() {
  local base="$1"
  if _email_drill_active; then
    printf '[DRILL] %s' "${base}"
  else
    printf '%s' "${base}"
  fi
}

_email_body() {
  local happened="$1" means="$2" action="$3" details="$4" drill_note=""
  if _email_drill_active; then
    drill_note="This is a drill (simulated outage); the real home ISP modem was not unplugged."$'\n'$'\n'
  fi
  printf '%s%s\n\n%s\n\n%s\n\nDetails\n%s\n' \
    "${drill_note}" "${happened}" "${means}" "${action}" "${details}"
}

# Prints subject, then a line of ---, then body. Kinds: switch|return|blocked|exit-change|ddns
cmd_preview_email() {
  local kind="${1:-}" when node reason oks from_node to_node ddns_ip wan_ip home_ddns details subj body
  when="$(_fmt_local_time)"
  case "${kind}" in
    switch)
      node="${2:-}"
      reason="${3:-home-wan-down}"
      load_config 2>/dev/null || true
      local fname
      fname="$(_exit_friendly "${node}")"
      subj="$(_email_subject "[UDM] Apple TVs moved to Tailscale")"
      details="exit=${node} exit_name=${fname} reason=${reason} time=${when}"
      body="$(_email_body \
        "Her Apple TVs switched to Tailscale through ${fname} because the VPN is down." \
        "They stay on that backup path until home ISP and the VPN recover." \
        "No action needed unless this was unexpected — streaming should keep working over the backup path." \
        "${details}")"
      ;;
    return)
      reason="${2:-vpn-back}"
      oks="${3:-}"
      load_config 2>/dev/null || true
      subj="$(_email_subject "[UDM] Apple TVs back on VPN")"
      details="reason=${reason} oks=${oks:-} time=${when}"
      body="$(_email_body \
        "$(_reason_plain "${reason}" "${oks}"). Apple TVs are back on the site-to-site VPN." \
        "Her Apple TVs are using the normal VPN path again (not Tailscale)." \
        "No action needed." \
        "${details}")"
      ;;
    blocked)
      reason="${2:-no-exit-node}"
      load_config 2>/dev/null || true
      local exit_list
      exit_list="$(_exit_names_joined)"
      subj="$(_email_subject "[UDM] Failover blocked: no exit node online")"
      details="reason=${reason} time=${when}"
      body="$(_email_body \
        "$(_reason_plain "${reason}"). Failover could not move the Apple TVs to Tailscale." \
        "Her Apple TVs stay on the broken VPN path until an exit node comes online or home ISP recovers. Her Apple TVs probably can't stream until this is fixed." \
        "Check that ${exit_list} are powered on, on the internet, and still approved as Tailscale exit nodes." \
        "${details}")"
      ;;
    exit-change)
      from_node="${2:-}"
      to_node="${3:-}"
      load_config 2>/dev/null || true
      local from_name to_name
      from_name="$(_exit_friendly "${from_node}")"
      to_name="$(_exit_friendly "${to_node}")"
      subj="$(_email_subject "[UDM] Apple TVs moved from ${from_name} to ${to_name}")"
      details="from=${from_node} to=${to_node} from_name=${from_name} to_name=${to_name} time=${when}"
      body="$(_email_body \
        "Apple TVs moved from ${from_name} to ${to_name}: ${from_name} stopped answering." \
        "Her Apple TVs are still on Tailscale, but the exit node changed to ${to_name}." \
        "No action needed unless ${from_name} should be back online — check power and Tailscale on that machine." \
        "${details}")"
      ;;
    ddns)
      home_ddns="${2:-}"
      ddns_ip="${3:-}"
      wan_ip="${4:-}"
      load_config 2>/dev/null || true
      subj="$(_email_subject "[UDM] Home WAN address may have changed")"
      details="HOME_DDNS=${home_ddns} now=${ddns_ip} HOME_WAN_IP=${wan_ip} time=${when}"
      body="$(_email_body \
        "Home DDNS (${home_ddns}) now resolves to ${ddns_ip}, which is not the configured home ISP address (${wan_ip})." \
        "Outage detection still pings ${wan_ip}. If the home ISP's permanent address changed, update HOME_WAN_IP in site.env; if this is only U5G/CGNAT failover of the name, you can ignore it." \
        "Update site.env only if the home ISP's address changed for good — otherwise no action." \
        "${details}")"
      ;;
    *)
      echo "Usage: $0 preview-email switch|return|blocked|exit-change|ddns …" >&2
      return 2
      ;;
  esac
  printf '%s\n---\n%s' "${subj}" "${body}"
}

_send_event_email() {
  local kind="$1"
  shift
  local preview subj body
  preview="$(cmd_preview_email "${kind}" "$@")" || return 0
  subj="$(printf '%s' "${preview}" | awk 'NR==1{print; exit}')"
  body="$(printf '%s' "${preview}" | awk 'BEGIN{p=0} /^---$/{p=1; next} p{print}')"
  _send_email "${subj}" "${body}"
}

# Pure: decide <mode> <vpn_ok> <inet_ok> <home_wan_up> <exit_ok> <fails> <oks>
# Prints: <action> <reason> <fails> <oks>
cmd_decide() {
  local mode="${1:-}" vpn_ok="${2:-0}" inet_ok="${3:-0}" home_wan_up="${4:-0}"
  local exit_ok="${5:-0}" fails="${6:-0}" oks="${7:-0}"
  local fail_th="${FAIL_THRESHOLD:-4}" recover_th="${RECOVER_THRESHOLD:-10}"

  if [[ "${mode}" != "normal" && "${mode}" != "tailscale" ]]; then
    echo "Usage: $0 decide <normal|tailscale> <vpn_ok> <inet_ok> <home_wan_up> <exit_ok> <fails> <oks>" >&2
    return 2
  fi

  if [[ "${mode}" == "normal" ]]; then
    if [[ "${vpn_ok}" -eq 1 ]]; then
      printf 'stay vpn-ok 0 0\n'
      return 0
    fi
    fails=$((fails + 1))
    if [[ "${fails}" -lt "${fail_th}" ]]; then
      printf 'stay vpn-down %s 0\n' "${fails}"
      return 0
    fi
    if [[ "${inet_ok}" -ne 1 ]]; then
      printf 'stay no-internet %s 0\n' "${fails}"
      return 0
    fi
    if [[ "${home_wan_up}" -eq 1 ]]; then
      printf 'stay not-home-wan %s 0\n' "${fails}"
      return 0
    fi
    if [[ "${exit_ok}" -ne 1 ]]; then
      printf 'blocked no-exit-node %s 0\n' "${fails}"
      return 0
    fi
    printf 'switch home-wan-down %s 0\n' "${fails}"
    return 0
  fi

  # mode=tailscale
  if [[ "${vpn_ok}" -eq 1 ]]; then
    oks=$((oks + 1))
    if [[ "${oks}" -ge "${recover_th}" ]]; then
      printf 'return vpn-back 0 %s\n' "${oks}"
      return 0
    fi
    printf 'stay vpn-recovering 0 %s\n' "${oks}"
    return 0
  fi
  if [[ "${exit_ok}" -ne 1 ]]; then
    printf 'return exit-lost 0 0\n'
    return 0
  fi
  printf 'stay vpn-down 0 0\n'
  return 0
}

cmd_apply() {
  local node="${1:-}" cidr="${2:-}"
  if [[ -z "${node}" || -z "${cidr}" ]]; then
    echo "Usage: $0 apply <exit_node> <source_cidr>" >&2
    return 2
  fi
  load_config || return 1
  if ! guard_present; then
    log "apply refused: guard missing"
    return 2
  fi
  : "${TV_PREF:?TV_PREF required}"
  : "${V30_CIDR:?V30_CIDR required}"
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    log "dry-run apply exit=${node} src=${cidr}"
    return 0
  fi
  # One-TV: TV_PREF, then 5265, then iptables, then exit node.
  # Whole-VLAN (Task 4): no 5265.
  _rule_add_from "${TV_PREF}" "${cidr}" lookup "${TS_TABLE}"
  if [[ "${cidr}" != "${V30_CIDR}" ]]; then
    _rule_add_from "${HOLD_PREF}" "${V30_CIDR}" goto "${ANCHOR_PREF}"
  fi
  _ipt_add nat POSTROUTING -s "${cidr}" -o tailscale0 -j MASQUERADE -m comment --comment "${COMMENT}"
  _ipt_add mangle FORWARD -s "${cidr}" -o tailscale0 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu -m comment --comment "${COMMENT}"
  if [[ "${V30_DNS_REMOTE:-0}" == "1" && -n "${V30_DNS:-}" ]]; then
    _ipt_add nat PREROUTING -i "${V30_IF}" -s "${cidr}" -p udp --dport 53 -d "${V30_DNS}" -j DNAT --to-destination "${DNS_FAILOVER_RESOLVER:-1.1.1.1}" -m comment --comment "${COMMENT}"
    _ipt_add nat PREROUTING -i "${V30_IF}" -s "${cidr}" -p tcp --dport 53 -d "${V30_DNS}" -j DNAT --to-destination "${DNS_FAILOVER_RESOLVER:-1.1.1.1}" -m comment --comment "${COMMENT}"
  fi
  tailscale set --exit-node="${node}" --exit-node-allow-lan-access=true
  ip route flush cache 2>/dev/null || true
  local cur
  cur="$(sysctl -n "${RP_KEY}" 2>/dev/null || true)"
  if [[ "${cur}" == "1" ]]; then
    _state_set rp_filter_old "${cur}"
    sysctl -w "${RP_KEY}=2" >/dev/null
  fi
  _flush_conntrack "${cidr}"
  _state_set applied_src "${cidr}"
  _state_set current_exit "${node}"
  _state_set mode tailscale
  log "apply exit=${node} src=${cidr}"
}

cmd_clear() {
  load_config || return 1
  : "${TV_PREF:?TV_PREF required}"
  local src old
  src="$(_state_get applied_src)"
  if [[ -z "${src}" && -n "${TEST_TV_IP:-}" ]]; then
    src="${TEST_TV_IP}"
  fi
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    log "dry-run clear"
    return 0
  fi
  tailscale set --exit-node=
  _rule_del_pref "${TV_PREF}"
  _rule_del_pref "${HOLD_PREF}"
  _ipt_del_comment nat POSTROUTING
  _ipt_del_comment nat PREROUTING
  _ipt_del_comment mangle FORWARD
  old="$(_state_get rp_filter_old)"
  if [[ -n "${old}" ]]; then
    sysctl -w "${RP_KEY}=${old}" >/dev/null 2>&1 || true
    _state_set rp_filter_old ""
  fi
  if [[ -n "${src}" ]]; then
    if [[ "${src}" == "${V30_CIDR}" ]]; then
      _flush_conntrack "${V30_CIDR}"
    else
      _flush_conntrack "$(_host_only "${src}")"
    fi
  fi
  _state_set applied_src ""
  _state_set current_exit ""
  _state_set exit_fail_count ""
  _state_set mode normal
  ip route flush cache 2>/dev/null || true
  log "clear"
}

cmd_force_normal() {
  cmd_clear
  cmd_drill_clear
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    log "dry-run guard.sh up"
    return 0
  fi
  "${SELF}/guard.sh" up
}

# --- Drill flag: simulate VPN/home ISP down without touching tun1 ---
_drill_load() {
  DRILL_VPN_DOWN=""
  DRILL_HOME_WAN_DOWN=""
  DRILL_EXPIRES=""
  [[ -f "${DRILL_FLAG}" ]] || return 1
  # shellcheck disable=SC1090
  . "${DRILL_FLAG}"
  DRILL_VPN_DOWN="${vpn_down:-0}"
  DRILL_HOME_WAN_DOWN="${home_wan_down:-0}"
  DRILL_EXPIRES="${expires_at:-0}"
  local now
  now="$(date +%s)"
  if [[ ! "${DRILL_EXPIRES}" =~ ^[0-9]+$ ]] || [[ "${now}" -ge "${DRILL_EXPIRES}" ]]; then
    log "drill flag expired or invalid; removing"
    rm -f "${DRILL_FLAG}"
    return 1
  fi
  return 0
}

cmd_drill_clear() {
  if [[ -f "${DRILL_FLAG}" ]]; then
    rm -f "${DRILL_FLAG}"
    log "drill flag cleared"
  fi
  return 0
}

# drill-set --vpn-down|--home-wan-down [--minutes N]  (minutes capped at 30)
cmd_drill_set() {
  local vpn=0 home_wan=0 minutes=15
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --vpn-down) vpn=1; shift ;;
      --home-wan-down) home_wan=1; shift ;;
      --minutes)
        minutes="${2:-15}"
        shift 2
        ;;
      *)
        echo "Usage: $0 drill-set [--vpn-down] [--home-wan-down] [--minutes N]" >&2
        return 2
        ;;
    esac
  done
  if [[ ! "${minutes}" =~ ^[0-9]+$ ]] || [[ "${minutes}" -lt 1 ]]; then
    echo "minutes must be a positive integer" >&2
    return 2
  fi
  if [[ "${minutes}" -gt "${DRILL_MAX_MINUTES}" ]]; then
    log "drill minutes ${minutes} capped to ${DRILL_MAX_MINUTES}"
    minutes="${DRILL_MAX_MINUTES}"
  fi
  mkdir -p "$(dirname "${DRILL_FLAG}")"
  local exp
  exp="$(( $(date +%s) + minutes * 60 ))"
  cat > "${DRILL_FLAG}" <<EOF
vpn_down=${vpn}
home_wan_down=${home_wan}
expires_at=${exp}
EOF
  chmod 600 "${DRILL_FLAG}"
  log "drill flag set vpn_down=${vpn} home_wan_down=${home_wan} expires_at=${exp} minutes=${minutes}"
  printf 'vpn_down=%s home_wan_down=%s expires_at=%s minutes=%s\n' "${vpn}" "${home_wan}" "${exp}" "${minutes}"
}

cmd_drill_status() {
  if _drill_load; then
    printf 'active vpn_down=%s home_wan_down=%s expires_at=%s\n' "${DRILL_VPN_DOWN}" "${DRILL_HOME_WAN_DOWN}" "${DRILL_EXPIRES}"
    return 0
  fi
  printf 'inactive\n'
  return 0
}

cmd_status() {
  load_config || return 1
  : "${TV_PREF:?TV_PREF required}"
  local mode="normal" ex="-" g="missing"
  if ip -4 rule show pref "${TV_PREF}" 2>/dev/null | grep -q .; then
    mode="tailscale"
  fi
  ex="$(_state_get current_exit)"
  [[ -n "${ex}" ]] || ex="-"
  if guard_present; then g="ok"; fi
  printf 'mode=%s exit=%s guard=%s\n' "${mode}" "${ex}" "${g}"
}

# Ping fixed HOME_WAN_IP. DDNS is not used for up/down (U5G moves DDNS).
# Prints 1 if home ISP answers, 0 if not. Side effect: DDNS change log/email once.
# Active drill flag overrides: home_wan_down=1 → 0; home_wan_down=0 → 1 (no real ping).
cmd_home_wan_up() {
  load_config || return 1
  if _drill_load; then
    if [[ "${DRILL_HOME_WAN_DOWN}" -eq 1 ]]; then
      printf '0\n'
      return 0
    fi
    printf '1\n'
    return 0
  fi
  local ip="${HOME_WAN_IP:-}"
  if [[ -z "${ip}" || "${ip}" == REPLACE_WITH_* ]]; then
    log "HOME_WAN_IP unset; treating home ISP as up (no switch)"
    printf '1\n'
    return 0
  fi
  local ddns_ip=""
  if [[ -n "${HOME_DDNS:-}" && "${HOME_DDNS}" != REPLACE_WITH_* ]]; then
    ddns_ip="$(getent ahostsv4 "${HOME_DDNS}" 2>/dev/null | awk '{print $1; exit}')"
  fi
  if [[ -n "${ddns_ip}" && "${ddns_ip}" != "${ip}" ]]; then
    local notified
    notified="$(_state_get ddns_change_notified)"
    if [[ "${notified}" != "${ddns_ip}" ]]; then
      log "HOME_DDNS ${HOME_DDNS} resolves to ${ddns_ip}, not HOME_WAN_IP ${ip} (likely U5G/CGNAT failover)"
      _send_event_email ddns "${HOME_DDNS}" "${ddns_ip}" "${ip}"
      _state_set ddns_change_notified "${ddns_ip}"
    fi
  fi
  if ping -c 2 -W 3 "${ip}" >/dev/null 2>&1; then
    printf '1\n'
    return 0
  fi
  printf '0\n'
  return 0
}

# Probe one EXIT_NODES entry. Online + ExitNodeOption required, then a real pong.
# Logs: exit_probe node=… online=0|1 option=0|1 ping=<ms>ms|timeout|skip
# Exit 0 only when ping returns a pong.
_exit_node_healthy() {
  local n="$1" st online=0 option=0 ping_out ping_rc ms=""
  st="$(tailscale status --json 2>/dev/null)" || {
    log "exit_probe node=${n} online=0 option=0 ping=skip status-json-failed"
    return 1
  }
  eval "$(printf '%s' "${st}" | python3 -c '
import json,sys
want=sys.argv[1]
d=json.load(sys.stdin)
online=0
option=0
for p in (d.get("Peer") or {}).values():
    ips=p.get("TailscaleIPs") or []
    if want in ips or want in (p.get("DNSName") or "") or want == (p.get("HostName") or ""):
        online=1 if p.get("Online") else 0
        option=1 if p.get("ExitNodeOption") else 0
        break
print("online=%d" % online)
print("option=%d" % option)
' "${n}" 2>/dev/null)" || {
    log "exit_probe node=${n} online=0 option=0 ping=skip parse-failed"
    return 1
  }
  if [[ "${online}" -ne 1 || "${option}" -ne 1 ]]; then
    log "exit_probe node=${n} online=${online} option=${option} ping=skip"
    return 1
  fi
  ping_rc=0
  ping_out="$(tailscale ping -c 1 --timeout=3s "${n}" 2>&1)" || ping_rc=$?
  if [[ "${ping_rc}" -eq 0 ]]; then
    ms="$(printf '%s' "${ping_out}" | grep -Eo '[0-9]+(\.[0-9]+)?[[:space:]]*ms' | head -n 1 | tr -d ' ')"
    [[ -n "${ms}" ]] || ms="ok"
    log "exit_probe node=${n} online=1 option=1 ping=${ms}"
    return 0
  fi
  log "exit_probe node=${n} online=1 option=1 ping=timeout"
  return 1
}

# First EXIT_NODES entry that is Online + ExitNodeOption + pong. Logs every probe.
cmd_pick_exit_node() {
  load_config || return 1
  local n
  # shellcheck disable=SC2086
  for n in ${EXIT_NODES:-}; do
    [[ -n "${n}" && "${n}" != REPLACE_WITH_* ]] || continue
    if _exit_node_healthy "${n}"; then
      printf '%s\n' "${n}"
      return 0
    fi
  done
  return 1
}

# Next healthy node after skip (for failover). Empty if none.
_pick_exit_node_except() {
  local skip="${1:-}" n
  # shellcheck disable=SC2086
  for n in ${EXIT_NODES:-}; do
    [[ -n "${n}" && "${n}" != REPLACE_WITH_* ]] || continue
    [[ "${n}" == "${skip}" ]] && continue
    if _exit_node_healthy "${n}"; then
      printf '%s\n' "${n}"
      return 0
    fi
  done
  return 1
}

# Path check from VLAN 30 gateway address; must not equal UDM's own public IP.
cmd_verify_path() {
  load_config || return 1
  local via own
  : "${V30_GW:?V30_GW required}"
  own="$(curl -4 -fsS --max-time 10 https://api.ipify.org 2>/dev/null || true)"
  via="$(curl -4 -fsS --max-time 10 --interface "${V30_GW}" https://api.ipify.org 2>/dev/null || true)"
  log "verify_path via=${via} own=${own}"
  [[ -n "${via}" ]] || return 1
  [[ -n "${own}" && "${via}" == "${own}" ]] && return 1
  return 0
}

_check_vpn() {
  if _drill_load && [[ "${DRILL_VPN_DOWN}" -eq 1 ]]; then
    return 1
  fi
  local peer="${TUNNEL_PEER:-}"
  [[ -n "${peer}" ]] || return 1
  ping -c 2 -W 3 "${peer}" >/dev/null 2>&1
}

_check_inet() {
  ping -c 2 -W 3 1.1.1.1 >/dev/null 2>&1 || ping -c 2 -W 3 8.8.8.8 >/dev/null 2>&1
}

cmd_once() {
  load_config || return 1
  local mode fails oks vpn_ok=0 inet_ok=0 home_wan_up=0 exit_ok=0
  local action reason node cur_exit

  if ! guard_present; then
    log "guard missing"
    if [[ "${DRY_RUN}" -eq 1 ]]; then
      log "dry-run would: clear + guard.sh up"
    else
      cmd_clear
      "${SELF}/guard.sh" up
    fi
    return 0
  fi

  mode="$(_state_get mode)"
  [[ -n "${mode}" ]] || mode="normal"
  fails="$(_state_get fails)"
  oks="$(_state_get oks)"
  [[ "${fails}" =~ ^[0-9]+$ ]] || fails=0
  [[ "${oks}" =~ ^[0-9]+$ ]] || oks=0

  _check_vpn && vpn_ok=1
  _check_inet && inet_ok=1
  home_wan_up="$(cmd_home_wan_up)"
  cur_exit="$(_state_get current_exit)"
  local exit_fails=0 first_healthy="" alt_healthy="" cur_ok=0 n
  exit_fails="$(_state_get exit_fail_count)"
  [[ "${exit_fails}" =~ ^[0-9]+$ ]] || exit_fails=0

  # One pass over EXIT_NODES: log every probe; remember first healthy and first ≠ current.
  # shellcheck disable=SC2086
  for n in ${EXIT_NODES:-}; do
    [[ -n "${n}" && "${n}" != REPLACE_WITH_* ]] || continue
    if _exit_node_healthy "${n}"; then
      [[ -z "${first_healthy}" ]] && first_healthy="${n}"
      if [[ -n "${cur_exit}" && "${n}" == "${cur_exit}" ]]; then
        cur_ok=1
      elif [[ -z "${alt_healthy}" ]]; then
        alt_healthy="${n}"
      fi
    fi
  done

  node=""
  if [[ "${mode}" == "tailscale" && -n "${cur_exit}" ]]; then
    if [[ "${cur_ok}" -eq 1 ]]; then
      _state_set exit_fail_count 0
      node="${cur_exit}"
    else
      exit_fails=$((exit_fails + 1))
      _state_set exit_fail_count "${exit_fails}"
      log "current exit ${cur_exit} unhealthy fails=${exit_fails}/2"
      if [[ "${exit_fails}" -ge 2 && -n "${alt_healthy}" ]]; then
        log "exit node failover ${cur_exit} -> ${alt_healthy} after ${exit_fails} failed checks"
        if [[ "${DRY_RUN}" -eq 1 ]]; then
          log "dry-run would: apply ${alt_healthy} ${V30_CIDR} then email exit-change"
        else
          local prev_exit="${cur_exit}"
          if cmd_apply "${alt_healthy}" "${V30_CIDR}"; then
            _send_event_email exit-change "${prev_exit}" "${alt_healthy}"
          else
            log "exit node failover apply failed"
          fi
        fi
        node="${alt_healthy}"
        _state_set exit_fail_count 0
      fi
    fi
  fi
  # For decide / switch-from-normal: any healthy exit counts.
  if [[ -z "${node}" ]]; then
    node="${first_healthy}"
  fi
  [[ -n "${first_healthy}" ]] && exit_ok=1

  local out
  out="$(cmd_decide "${mode}" "${vpn_ok}" "${inet_ok}" "${home_wan_up}" "${exit_ok}" "${fails}" "${oks}")"
  action="${out%% *}"
  reason="$(printf '%s' "${out}" | awk '{print $2}')"
  fails="$(printf '%s' "${out}" | awk '{print $3}')"
  oks="$(printf '%s' "${out}" | awk '{print $4}')"
  _state_set fails "${fails}"
  _state_set oks "${oks}"
  local line="once mode=${mode} vpn=${vpn_ok} inet=${inet_ok} home_wan=${home_wan_up} exit=${exit_ok} -> ${action} ${reason} fails=${fails} oks=${oks}"
  log "${line}"
  printf '%s\n' "${line}"

  case "${action}" in
    stay)
      ;;
    switch)
      if [[ -z "${node}" ]]; then
        log "switch skipped: no exit node"
        return 0
      fi
      if [[ "${DRY_RUN}" -eq 1 ]]; then
        log "dry-run would: apply ${node} ${V30_CIDR} then verify_path then email"
        return 0
      fi
      if ! cmd_apply "${node}" "${V30_CIDR}"; then
        log "switch apply failed"
        return 0
      fi
      if ! cmd_verify_path; then
        log "verify_path failed; undoing"
        cmd_clear
        _state_set mode normal
        return 0
      fi
      _state_set mode tailscale
      _state_set blocked_mailed ""
      _send_event_email switch "${node}" "${reason}"
      ;;
    return)
      if [[ "${DRY_RUN}" -eq 1 ]]; then
        log "dry-run would: clear then email back on VPN (${reason})"
        return 0
      fi
      cmd_clear
      _state_set mode normal
      _state_set blocked_mailed ""
      _send_event_email return "${reason}" "${oks}"
      ;;
    blocked)
      if [[ "${DRY_RUN}" -eq 1 ]]; then
        log "dry-run would: blocked no-exit-node (email at most once)"
        return 0
      fi
      if [[ "$(_state_get blocked_mailed)" != "1" ]]; then
        _send_event_email blocked "${reason}"
        _state_set blocked_mailed "1"
      fi
      ;;
  esac
}

cmd_run() {
  load_config || return 1
  local interval="${INTERVAL:-30}"
  if [[ "${interval}" -lt 30 ]]; then
    log "INTERVAL ${interval} clamped to 30"
    interval=30
  fi
  cmd_force_normal
  log "run started interval=${interval} dry_run=${DRY_RUN}"
  while true; do
    cmd_once || true
    sleep "${interval}"
  done
}

usage() {
  echo "Usage: $0 apply <exit_node> <source_cidr> | clear | force-normal | status |" >&2
  echo "          decide … | home_wan_up | pick_exit_node | verify_path | once | run |" >&2
  echo "          preview-email switch|return|blocked|exit-change|ddns … |" >&2
  echo "          drill-set [--vpn-down] [--home-wan-down] [--minutes N] | drill-clear | drill-status" >&2
  echo "          [--dry-run]" >&2
  exit 2
}

# Accept --dry-run before or after the subcommand.
ARGS=()
for a in "$@"; do
  if [[ "${a}" == "--dry-run" ]]; then
    DRY_RUN=1
  else
    ARGS+=("${a}")
  fi
done
set -- "${ARGS[@]}"

case "${1:-}" in
  apply) shift; cmd_apply "$@" ;;
  clear) cmd_clear ;;
  force-normal) cmd_force_normal ;;
  status) cmd_status ;;
  decide) shift; cmd_decide "$@" ;;
  home_wan_up) cmd_home_wan_up ;;
  pick_exit_node) cmd_pick_exit_node ;;
  verify_path) cmd_verify_path ;;
  once) cmd_once ;;
  run) cmd_run ;;
  preview-email) shift; cmd_preview_email "$@" ;;
  drill-set) shift; cmd_drill_set "$@" ;;
  drill-clear) cmd_drill_clear ;;
  drill-status) cmd_drill_status ;;
  *) usage ;;
esac
