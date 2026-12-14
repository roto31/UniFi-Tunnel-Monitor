#!/bin/zsh
# TV failover setup wizard (public entrypoint). Stranger-facing — no site-specific defaults.
#   zsh mac/tv-failover-setup.zsh [--config <file>] [--reconfigure]
# TVFO_NO_GUI=1 → terminal prompts (tests). TVFO_SETUP_SKIP_REMOTE=1 → no SSH/survey.
# TVFO_SETUP_SKIP_INSTALL=1 → do not offer install/route-test/drill scripts.
emulate -L zsh
setopt pipe_fail
# Do not use err_return — Cancel paths call cancel_stop (exit 0) after ask_* returns 1.
autoload -U colors && colors

TVFO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="${TVFO_ROOT}/config/site.env"
RECONFIGURE=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --config) CONFIG="$2"; shift 2 ;;
    --reconfigure) RECONFIGURE=1; shift ;;
    --help|-h)
      print -r -- "Usage: zsh $0 [--config <file>] [--reconfigure]"
      exit 0
      ;;
    *) print -r -- "Unknown arg: $1" >&2; exit 2 ;;
  esac
done

STAMP=$(date +%Y%m%d%H%M%S)
REPORT="$HOME/Downloads/tv-failover-setup-${STAMP}.txt"
WORK=$(mktemp -d /tmp/tvfo-setup.XXXXXX) || exit 1
LOG=$WORK/step.log
DRAFT=$WORK/draft.env
AUTH_KEY=""  # memory only; never written
SKIP_REMOTE=0
[[ "${TVFO_SETUP_SKIP_REMOTE:-}" == "1" ]] && SKIP_REMOTE=1
SKIP_INSTALL=0
[[ "${TVFO_SETUP_SKIP_INSTALL:-}" == "1" ]] && SKIP_INSTALL=1

STEPS=(
  "Welcome"
  "Remote gateway SSH"
  "Compatibility"
  "TV network survey"
  "Home WAN / DDNS"
  "Exit nodes"
  "Tailscale sign-in"
  "Speed test settings"
  "Test host + advanced"
  "Write config"
  "Install (optional)"
)

# shellcheck disable=SC1091
source "${TVFO_ROOT}/mac/lib/gates.zsh"
# shellcheck disable=SC1091
source "${TVFO_ROOT}/mac/lib/dialogs.zsh"
# shellcheck disable=SC1091
source "${TVFO_ROOT}/mac/lib/ts_login.zsh"

typeset -A CFG
CFG=()

load_existing() {
  [[ -f "${CONFIG}" ]] || return 0
  local line k v
  while IFS= read -r line || [[ -n "${line}" ]]; do
    [[ "${line}" == \#* || -z "${line}" ]] && continue
    [[ "${line}" == *=* ]] || continue
    k="${line%%=*}"
    v="${line#*=}"
    v="${v#\"}"
    v="${v%\"}"
    CFG[$k]="$v"
  done < "${CONFIG}"
}

draft_set() {
  local k="$1" v="$2"
  CFG[$k]="$v"
}

cancel_stop() {
  # Step was entered (gate set TVFO_CURRENT_GATE) — never leave it as NOT RUN.
  if (( TVFO_CURRENT_GATE > 0 )); then
    RESULT[TVFO_CURRENT_GATE]=CANCELLED
  fi
  print -r -- "$fg_bold[yellow]Cancelled.$reset_color" >>$LOG
  DONE+=("cancelled before write")
  summary
  rm -rf $WORK
  exit 0
}

# After ask_*: 0=ok, 1=user Cancel → cancel_stop, 3=osascript error → FAIL step.
wizard_after_dialog() {
  local rc="${1:-1}"
  if (( rc == 0 )); then
    return 0
  fi
  if (( rc == 3 )); then
    print -r -- "osascript error: ${TVFO_DIALOG_ERROR:-unknown}" >>$LOG
    print -r -- "repair: Ensure Terminal (or iTerm) may control the computer (System Settings → Privacy → Accessibility), then re-run. Multi-line prompts are passed as argv — if this persists, paste the osascript error above." >>$LOG
    return 1
  fi
  cancel_stop
}

wizard_ask_yes() {
  ask_yes "$@"
  wizard_after_dialog $?
}

# Soft yes/no: 0=Yes, 1=No/Cancel (continue without cancel_stop), 2=osascript error (caller return 1).
wizard_ask_yes_soft() {
  ask_yes "$@"
  local rc=$?
  if (( rc == 3 )); then
    print -r -- "osascript error: ${TVFO_DIALOG_ERROR:-unknown}" >>$LOG
    print -r -- "repair: Ensure Terminal (or iTerm) may control the computer (System Settings → Privacy → Accessibility), then re-run. Multi-line prompts are passed as argv — if this persists, paste the osascript error above." >>$LOG
    return 2
  fi
  return "${rc}"
}

# Redirect (not $()) so ask_* runs in this shell and TVFO_DIALOG_ERROR survives.
wizard_ask_text() {
  local out rc tmp
  tmp="$(mktemp -t tvfo-ask.XXXXXX)" || return 1
  ask_text "$@" >"${tmp}"
  rc=$?
  out="$(cat "${tmp}")"
  rm -f "${tmp}"
  wizard_after_dialog "${rc}" || return $?
  printf '%s\n' "${out}"
}

wizard_ask_secret() {
  local out rc tmp
  tmp="$(mktemp -t tvfo-ask.XXXXXX)" || return 1
  ask_secret "$@" >"${tmp}"
  rc=$?
  out="$(cat "${tmp}")"
  rm -f "${tmp}"
  wizard_after_dialog "${rc}" || return $?
  printf '%s\n' "${out}"
}

wizard_ask_choice() {
  local out rc tmp
  tmp="$(mktemp -t tvfo-ask.XXXXXX)" || return 1
  ask_choice "$@" >"${tmp}"
  rc=$?
  out="$(cat "${tmp}")"
  rm -f "${tmp}"
  wizard_after_dialog "${rc}" || return $?
  printf '%s\n' "${out}"
}

wizard_notify() {
  notify "$@"
  wizard_after_dialog $?
}

# Merge CFG into CONFIG. Keep existing keys not in CFG when --reconfigure.
# Never writes AUTH_KEY or any tskey-auth-* value.
write_config() {
  local tmp dir existing_file
  dir="$(dirname "${CONFIG}")"
  mkdir -p "${dir}"
  existing_file="${CONFIG}"
  typeset -A keep
  keep=()
  if [[ -f "${existing_file}" ]]; then
    local line k v
    while IFS= read -r line || [[ -n "${line}" ]]; do
      [[ "${line}" == \#* || -z "${line}" ]] && continue
      [[ "${line}" == *=* ]] || continue
      k="${line%%=*}"
      v="${line#*=}"
      v="${v#\"}"
      v="${v%\"}"
      keep[$k]="$v"
    done < "${existing_file}"
  fi
  # New values win; on reconfigure, keep keys we never asked about.
  local k
  for k in ${(k)CFG}; do
    keep[$k]="${CFG[$k]}"
  done
  # Strip any auth key that somehow landed in the map
  for k in ${(k)keep}; do
    if [[ "${keep[$k]}" == tskey-auth-* ]]; then
      unset "keep[$k]"
    fi
  done
  unset 'keep[AUTH_KEY]' 2>/dev/null || true

  tmp="$(mktemp "${dir}/site.env.XXXXXX")"
  # Keep `local` outside the redirected group so prints cannot leak to the terminal.
  local known="UDM TV_VLAN_ID UDM_TUNNEL_ADDR TUNNEL_PEER HOME_DDNS HOME_WAN_IP TAILSCALE_HOSTNAME EXIT_NODES EXIT_NODE_NAMES TEST_TV_IP OTHER_TV_IP V30_IF V30_CIDR V30_GW VPN_IF TV_PREF HAS_IPV6_V30 V30_DNS V30_DNS_REMOTE DNS_FAILOVER_RESOLVER INTERVAL FAIL_THRESHOLD RECOVER_THRESHOLD SPEEDTEST_PORT"
  {
    print -r -- "# Written by tv-failover-setup.zsh ${STAMP}. chmod 600."
    print -r -- "UDM=\"${keep[UDM]:-REPLACE_WITH_REMOTE_GATEWAY_LAN_IP}\""
    print -r -- "TV_VLAN_ID=\"${keep[TV_VLAN_ID]:-30}\""
    print -r -- "UDM_TUNNEL_ADDR=\"${keep[UDM_TUNNEL_ADDR]:-REPLACE_WITH_GATEWAY_TUNNEL_IPV4}\""
    print -r -- "TUNNEL_PEER=\"${keep[TUNNEL_PEER]:-REPLACE_WITH_HOME_TUNNEL_IPV4}\""
    print -r -- "HOME_DDNS=\"${keep[HOME_DDNS]:-REPLACE_WITH_HOME_DDNS_NAME}\""
    print -r -- "HOME_WAN_IP=\"${keep[HOME_WAN_IP]:-REPLACE_WITH_HOME_WAN_IPV4}\""
    print -r -- "TAILSCALE_HOSTNAME=\"${keep[TAILSCALE_HOSTNAME]:-REPLACE_WITH_TAILSCALE_HOSTNAME}\""
    print -r -- "EXIT_NODES=\"${keep[EXIT_NODES]:-REPLACE_WITH_PRIMARY_EXIT_NODE REPLACE_WITH_SECONDARY_EXIT_NODE}\""
    print -r -- "EXIT_NODE_NAMES=\"${keep[EXIT_NODE_NAMES]:-REPLACE_WITH_PRIMARY_EXIT_NAME|REPLACE_WITH_SECONDARY_EXIT_NAME}\""
    print -r -- "TEST_TV_IP=\"${keep[TEST_TV_IP]:-REPLACE_WITH_TEST_APPLE_TV_IPV4}\""
    print -r -- "OTHER_TV_IP=\"${keep[OTHER_TV_IP]:-REPLACE_WITH_OTHER_APPLE_TV_IPV4}\""
    print -r -- "V30_IF=\"${keep[V30_IF]:-}\""
    print -r -- "V30_CIDR=\"${keep[V30_CIDR]:-}\""
    print -r -- "V30_GW=\"${keep[V30_GW]:-}\""
    print -r -- "VPN_IF=\"${keep[VPN_IF]:-}\""
    print -r -- "TV_PREF=\"${keep[TV_PREF]:-}\""
    print -r -- "HAS_IPV6_V30=\"${keep[HAS_IPV6_V30]:-0}\""
    print -r -- "V30_DNS=\"${keep[V30_DNS]:-}\""
    print -r -- "V30_DNS_REMOTE=\"${keep[V30_DNS_REMOTE]:-0}\""
    print -r -- "DNS_FAILOVER_RESOLVER=\"${keep[DNS_FAILOVER_RESOLVER]:-1.1.1.1}\""
    print -r -- "INTERVAL=\"${keep[INTERVAL]:-30}\""
    print -r -- "FAIL_THRESHOLD=\"${keep[FAIL_THRESHOLD]:-4}\""
    print -r -- "RECOVER_THRESHOLD=\"${keep[RECOVER_THRESHOLD]:-10}\""
    if [[ -n "${keep[SPEEDTEST_PORT]:-}" ]]; then
      print -r -- "SPEEDTEST_PORT=\"${keep[SPEEDTEST_PORT]}\""
    fi
    # Preserve unknown keys (e.g. SPECIAL= from tests / operator extras)
    for k in ${(k)keep}; do
      if [[ " ${known} " != *" ${k} "* ]]; then
        print -r -- "${k}=\"${keep[$k]}\""
      fi
    done
  } >"${tmp}"
  chmod 600 "${tmp}"
  mv "${tmp}" "${CONFIG}"
}

# ---------- gates ----------
s_welcome() {
  local msg
  msg="This wizard configures Apple TV VLAN failover over Tailscale during a home ISP outage.

You need:
• A far-end UniFi gateway (UniFi OS 2.x+) that supports TUN mode, SSH as root
• An OpenVPN site-to-site tunnel to home
• A Tailscale account and one or two exit nodes that stay powered on
• It installs the community package tailscale-unifi v3.3.13
  https://github.com/SierraSoftworks/tailscale-unifi

Continue?"
  wizard_ask_yes "TV failover setup" "${msg}" || return 1
  DONE+=("welcome accepted")
}

s_ssh() {
  local addr
  if (( RECONFIGURE )) && [[ -n "${CFG[UDM]:-}" && "${CFG[UDM]}" != REPLACE_WITH_* ]]; then
    addr="${CFG[UDM]}"
  else
    addr="$(wizard_ask_text "Remote gateway" "LAN IPv4 of the far-end UniFi gateway (SSH as root):" "${CFG[UDM]:-}")" || return 1
  fi
  draft_set UDM "${addr}"
  if (( SKIP_REMOTE )); then
    print -r -- "SKIP_REMOTE: SSH not tested" >>$LOG
    DONE+=("UDM=${addr} (SSH skipped)")
    return 0
  fi
  if ! ssh -o BatchMode=yes -o ConnectTimeout=8 -o StrictHostKeyChecking=accept-new \
      "root@${addr}" true >>$LOG 2>&1; then
    print -r -- "SSH to root@${addr} failed (BatchMode). Add your Mac's SSH public key to the gateway (UniFi OS → Console → Advanced → SSH), then re-run." >>$LOG
    return 1
  fi
  DONE+=("SSH ok root@${addr}")
}

s_compat() {
  if (( SKIP_REMOTE )); then
    DONE+=("compat skipped (SKIP_REMOTE)")
    return 0
  fi
  local model fw has_tun out
  model="$(ssh -o BatchMode=yes -o ConnectTimeout=8 "root@${CFG[UDM]}" "ubnt-device-info model" 2>>$LOG)" || model=""
  fw="$(ssh -o BatchMode=yes -o ConnectTimeout=8 "root@${CFG[UDM]}" "ubnt-device-info firmware_detail" 2>>$LOG)" || fw=""
  has_tun=0
  ssh -o BatchMode=yes -o ConnectTimeout=8 "root@${CFG[UDM]}" "test -e /dev/net/tun" >>$LOG 2>&1 && has_tun=1
  # shellcheck disable=SC1091
  SURVEY_LIB_ONLY=1
  source "${TVFO_ROOT}/mac/udm-survey.zsh" 2>/dev/null || true
  if typeset -f check_compat >/dev/null 2>&1; then
    out="$(check_compat "${model}" "${fw}" "${has_tun}" 2>>$LOG)" || {
      wizard_notify "Unsupported gateway" "This gateway is not supported: ${out:-unknown}. See the tailscale-unifi README for TUN-capable UniFi OS devices." || true
      print -r -- "unsupported: ${out}" >>$LOG
      return 1
    }
    if print -r -- "${out}" | grep -q '^notice:'; then
      wizard_notify "Notice" "$(print -r -- "${out}" | grep '^notice:' | head -n 3)" || return 1
    fi
    DONE+=("compat ok (${model})")
  else
    DONE+=("compat: check_compat unavailable; continuing")
  fi
}

s_survey() {
  local vlan
  vlan="$(wizard_ask_text "TV network" "VLAN id for the Apple TV network (bridge br<id>):" "${CFG[TV_VLAN_ID]:-30}")" || return 1
  draft_set TV_VLAN_ID "${vlan}"
  if (( SKIP_REMOTE )); then
    draft_set V30_IF "${CFG[V30_IF]:-br${vlan}}"
    draft_set V30_CIDR "${CFG[V30_CIDR]:-192.0.2.0/24}"
    draft_set V30_GW "${CFG[V30_GW]:-192.0.2.1}"
    draft_set VPN_IF "${CFG[VPN_IF]:-tun1}"
    draft_set TUNNEL_PEER "${CFG[TUNNEL_PEER]:-198.51.100.1}"
    draft_set UDM_TUNNEL_ADDR "${CFG[UDM_TUNNEL_ADDR]:-198.51.100.2}"
    draft_set TV_PREF "${CFG[TV_PREF]:-5199}"
    draft_set HAS_IPV6_V30 "${CFG[HAS_IPV6_V30]:-0}"
    draft_set V30_DNS_REMOTE "${CFG[V30_DNS_REMOTE]:-0}"
    DONE+=("survey skipped; draft TV VLAN ${vlan}")
    return 0
  fi
  # Persist VLAN then run survey (writes/merges site.env keys)
  write_config
  if ! zsh "${TVFO_ROOT}/mac/udm-survey.zsh" --config "${CONFIG}" >>$LOG 2>&1; then
    print -r -- "Survey failed — see log" >>$LOG
    return 1
  fi
  load_existing
  if [[ "${CFG[HAS_IPV6_V30]:-0}" == "1" ]]; then
    wizard_notify "IPv6 on TV network" "This TV network has IPv6. Streaming apps can reach the internet over IPv6 and skip both the VPN and Tailscale failover (IPv4 only). Turn IPv6 off for that network in UniFi if you want apps to always use the tunnel path." || return 1
  fi
  wizard_ask_yes "Survey results" "Found bridge=${CFG[V30_IF]:-?} range=${CFG[V30_CIDR]:-?} VPN=${CFG[VPN_IF]:-?} peer=${CFG[TUNNEL_PEER]:-?}. Continue?" || return 1
  DONE+=("survey ok ${CFG[V30_IF]:-} ${CFG[V30_CIDR]:-}")
}

s_home_wan() {
  local ddns wan_ip
  ddns="$(wizard_ask_text "Home DDNS" "Home DDNS hostname (or leave blank if unused):" "${CFG[HOME_DDNS]:-}")" || return 1
  wan_ip="$(wizard_ask_text "Home WAN IP" "Fixed home ISP public IPv4 (for outage detection; not DDNS):" "${CFG[HOME_WAN_IP]:-}")" || return 1
  draft_set HOME_DDNS "${ddns}"
  draft_set HOME_WAN_IP "${wan_ip}"
  if [[ -n "${wan_ip}" && "${wan_ip}" != REPLACE_WITH_* ]]; then
    if ! ping -c 1 -W 2 "${wan_ip}" >/dev/null 2>&1; then
      wizard_notify "Ping blocked" "Could not ping ${wan_ip} from this Mac. On the home gateway, allow IPv4 echo request from External to the gateway if you want this check. The wizard continues." || return 1
      print -r -- "home WAN ping failed (warn only)" >>$LOG
    fi
  fi
  DONE+=("HOME_DDNS/HOME_WAN_IP set")
}

s_exits() {
  local -a exits=() names=()
  local picked line rc
  if command -v tailscale >/dev/null 2>&1 && (( ! SKIP_REMOTE )); then
    local json peers
    json="$(tailscale status --json 2>/dev/null)" || json=""
    if [[ -n "${json}" ]]; then
      peers="$(print -r -- "${json}" | python3 -c '
import json,sys
d=json.load(sys.stdin)
for p in (d.get("Peer") or {}).values():
    if not p.get("ExitNodeOption"):
        continue
    ips=p.get("TailscaleIPs") or []
    name=(p.get("HostName") or p.get("DNSName") or (ips[0] if ips else "")).split(".")[0]
    ip=ips[0] if ips else name
    print("%s\t%s" % (ip, name))
' 2>/dev/null)" || peers=""
    fi
    if [[ -n "${peers}" ]]; then
      local -a items=()
      local ip name
      while IFS=$'\t' read -r ip name; do
        [[ -n "${ip}" ]] && items+=("${ip} (${name})")
      done <<< "${peers}"
      if (( ${#items} )); then
        picked="$(wizard_ask_choice "Exit nodes" "Pick exit nodes in order (primary first). Multi-select OK." "${items[@]}" --multi)" || return 1
        while IFS= read -r line; do
          [[ -z "${line}" ]] && continue
          exits+=("${line%% *}")
          name="${line#*(}"
          name="${name%)}"
          names+=("${name}")
        done <<< "${picked}"
      fi
    fi
  fi
  if (( ${#exits} == 0 )); then
    line="$(wizard_ask_text "Exit nodes" "Space-separated Tailscale names or IPs (primary first):" "${CFG[EXIT_NODES]:-}")" || return 1
    exits=(${=line})
    line="$(ask_text "Exit node names" "Friendly labels pipe-separated (same order), or blank:" "${CFG[EXIT_NODE_NAMES]:-}")"
    rc=$?
    if (( rc == 3 )); then
      wizard_after_dialog 3 || return 1
    elif (( rc == 0 )) && [[ -n "${line}" ]]; then
      draft_set EXIT_NODE_NAMES "${line}"
    fi
  else
    draft_set EXIT_NODE_NAMES "${(j:|:)names}"
  fi
  (( ${#exits} )) || { print -r -- "Need at least one exit node" >>$LOG; return 1; }
  draft_set EXIT_NODES "${(j: :)exits}"
  DONE+=("EXIT_NODES=${CFG[EXIT_NODES]}")
}

s_tailscale() {
  local host method rc ts_json ts_file signed_in=0 default_host
  default_host="${CFG[TAILSCALE_HOSTNAME]:-}"
  if (( ! SKIP_REMOTE )) && [[ -n "${CFG[UDM]:-}" && "${CFG[UDM]}" != REPLACE_WITH_* ]]; then
    ts_file="${WORK}/ts-status.json"
    # Read-only: never runs tailscale up / login.
    if ssh -o BatchMode=yes -o ConnectTimeout=8 "root@${CFG[UDM]}" "tailscale status --json" >"${ts_file}" 2>>$LOG; then
      if tvfo_ts_login_from_json "${ts_file}"; then
        signed_in=1
        [[ -z "${default_host}" || "${default_host}" == REPLACE_WITH_* ]] && default_host="${TVFO_TS_SELF_HOST}"
        print -r -- "tailscale BackendState=Running Self=${TVFO_TS_SELF_HOST}" >>$LOG
      else
        print -r -- "tailscale BackendState=${TVFO_TS_BACKEND_STATE:-unknown} (not signed in)" >>$LOG
      fi
    else
      print -r -- "tailscale status --json via SSH failed (continuing; will offer sign-in methods)" >>$LOG
    fi
  fi
  host="$(wizard_ask_text "Tailscale hostname" "Hostname for this gateway on the tailnet:" "${default_host}")" || return 1
  draft_set TAILSCALE_HOSTNAME "${host}"
  if (( SKIP_REMOTE )); then
    # Optional auth key prompt for tests — must never land in config/log
    wizard_ask_yes_soft "Auth key (optional)" "Provide a one-time Tailscale auth key now? (tests may say no)"
    rc=$?
    (( rc == 2 )) && return 1
    if (( rc == 0 )); then
      AUTH_KEY="$(wizard_ask_secret "Auth key" "Paste auth key (not saved):")" || return 1
      # Intentionally discard without writing
      AUTH_KEY=""
    fi
    DONE+=("Tailscale hostname set; remote sign-in skipped")
    return 0
  fi

  # Step 7 itself only records intent — it does not run tailscale up.
  # Actual login happens only if Step 11 runs udm-install-tailscale.zsh.
  if (( signed_in )); then
    method="$(wizard_ask_choice "Tailscale sign-in" "Gateway is already on the tailnet. Keep the current session, or sign in again?" \
      "Already signed in as ${TVFO_TS_SELF_HOST} (keep)" \
      "Sign in again")" || return 1
    if [[ "${method}" == Already* || "${method}" == *"(keep)"* ]]; then
      AUTH_KEY=""
      DONE+=("Tailscale already signed in as ${TVFO_TS_SELF_HOST}; kept (no up/login)")
      DONE+=("TAILSCALE_HOSTNAME=${host}")
      return 0
    fi
  fi

  method="$(wizard_ask_choice "Tailscale sign-in" "How should the gateway join Tailscale?" "Open login URL in browser" "One-time auth key")" || return 1
  if [[ "${method}" == *"auth key"* ]]; then
    AUTH_KEY="$(wizard_ask_secret "Auth key" "Paste a one-time auth key (sent once over SSH; never saved):")" || return 1
    # Installer path later; for wizard-only we do not run tailscale up unless install offered.
    print -r -- "auth key received in memory (not written)" >>$LOG
    AUTH_KEY=""
  else
    DONE+=("login URL path chosen (run installer to complete)")
  fi
  DONE+=("TAILSCALE_HOSTNAME=${host}")
}

s_speedtest() {
  # Parked until Tunnel Monitor 1.10.0
  wizard_notify "Speed test" "VPN/Tailscale speed test settings require Tunnel Monitor 1.10.0+. Skipping for now — you can configure them after that release." || return 1
  DONE+=("speed test settings skipped (need Tunnel Monitor 1.10.0+)")
}

s_advanced() {
  local tv other adv interval fail recover rc
  tv="$(wizard_ask_text "Test Apple TV" "IPv4 of one Apple TV for the routing proof:" "${CFG[TEST_TV_IP]:-}")" || return 1
  other="$(wizard_ask_text "Other TV host" "Another TV-VLAN host that must stay on the VPN during the proof:" "${CFG[OTHER_TV_IP]:-}")" || return 1
  draft_set TEST_TV_IP "${tv}"
  draft_set OTHER_TV_IP "${other}"
  interval="${CFG[INTERVAL]:-30}"
  fail="${CFG[FAIL_THRESHOLD]:-4}"
  recover="${CFG[RECOVER_THRESHOLD]:-10}"
  wizard_ask_yes_soft "Advanced" "Change advanced settings (poll interval / thresholds)?"
  rc=$?
  (( rc == 2 )) && return 1
  if (( rc == 0 )); then
    interval="$(wizard_ask_text "Interval" "Poll interval seconds (minimum 30):" "${interval}")" || return 1
    if [[ ! "${interval}" =~ ^[0-9]+$ ]] || [[ "${interval}" -lt 30 ]]; then
      print -r -- "INTERVAL ${interval} rejected (must be >= 30)" >>$LOG
      wizard_notify "Invalid interval" "INTERVAL must be at least 30 seconds." || true
      return 1
    fi
    fail="$(wizard_ask_text "Fail threshold" "VPN failures before switch:" "${fail}")" || return 1
    recover="$(wizard_ask_text "Recover threshold" "Good VPN checks before return:" "${recover}")" || return 1
  fi
  draft_set INTERVAL "${interval}"
  draft_set FAIL_THRESHOLD "${fail}"
  draft_set RECOVER_THRESHOLD "${recover}"
  DONE+=("TEST_TV_IP=${tv}; INTERVAL=${interval}")
}

s_write() {
  local email_note="log only (no Tunnel Monitor send-email.sh on gateway yet — install Tunnel Monitor for email)"
  if (( ! SKIP_REMOTE )) && [[ -n "${CFG[UDM]:-}" ]]; then
    if ssh -o BatchMode=yes -o ConnectTimeout=5 "root@${CFG[UDM]}" "test -x /data/tunnel-monitor/send-email.sh" >>$LOG 2>&1; then
      email_note="email via Tunnel Monitor send-email.sh"
    fi
  elif (( SKIP_REMOTE )); then
    email_note="log only (remote email helper not checked)"
  fi
  wizard_ask_yes "Write config" "Write ${CONFIG} (chmod 600)?
UDM=${CFG[UDM]:-}
EXIT_NODES=${CFG[EXIT_NODES]:-}
TEST_TV_IP=${CFG[TEST_TV_IP]:-}
INTERVAL=${CFG[INTERVAL]:-30}
Alerts: ${email_note}" || return 1
  write_config
  # Prove no auth key leaked
  if grep -R -n 'tskey-auth-' "${CONFIG}" "${LOG}" "${REPORT}" 2>/dev/null | grep -q .; then
    print -r -- "FATAL: auth key leaked into config/log" >>$LOG
    return 1
  fi
  DONE+=("wrote ${CONFIG}; ${email_note}")
  print -r -- "email_mode=${email_note}" >>"${REPORT}"
}

s_install() {
  local rc
  if (( SKIP_INSTALL )); then
    DONE+=("install chain skipped (TVFO_SETUP_SKIP_INSTALL=1)")
    return 0
  fi
  wizard_ask_yes_soft "Install" "Run install Tailscale → route test → install failover now? (stop on any failure)"
  rc=$?
  (( rc == 2 )) && return 1
  if (( rc != 0 )); then
    DONE+=("install deferred")
    return 0
  fi
  zsh "${TVFO_ROOT}/mac/udm-install-tailscale.zsh" --config "${CONFIG}" || return 1
  zsh "${TVFO_ROOT}/mac/udm-route-test.zsh" --config "${CONFIG}" || return 1
  zsh "${TVFO_ROOT}/mac/udm-install-failover.zsh" --config "${CONFIG}" || return 1
  wizard_ask_yes_soft "Drills" "Run optional drills later from the README. Offer home-wan drill now?"
  rc=$?
  (( rc == 2 )) && return 1
  if (( rc == 0 )); then
    zsh "${TVFO_ROOT}/mac/udm-drill.zsh" home-wan --config "${CONFIG}" || return 1
  fi
  DONE+=("install chain finished")
}

# ---------- main ----------
mkdir -p "$HOME/Downloads"
: > "${REPORT}"
print -r -- "TV failover setup ${STAMP}" >>"${REPORT}"
print -r -- "config=${CONFIG} reconfigure=${RECONFIGURE}" >>"${REPORT}"

trap 'rm -rf $WORK' EXIT

load_existing
if (( RECONFIGURE )); then
  print -r -- "$fg_bold[cyan]Reconfigure mode — existing keys kept unless you change them.$reset_color"
fi

print -r -- "$fg_bold[cyan]TV failover setup wizard$reset_color"
print -r -- "Report: ${REPORT}"
print -r -- "Config: ${CONFIG}"

gate 1  s_welcome   "Re-run the wizard when ready."
gate 2  s_ssh       "Enable SSH on the gateway and authorize this Mac's key."
gate 3  s_compat    "Use a TUN-capable UniFi OS gateway; see tailscale-unifi README."
gate 4  s_survey    "Fix VLAN / VPN on the gateway, then re-run."
gate 5  s_home_wan  "Set a fixed home WAN IPv4 for outage detection."
gate 6  s_exits     "Approve exit nodes in the Tailscale admin console."
gate 7  s_tailscale "Complete Tailscale login on the gateway via the installer."
gate 8  s_speedtest "Install Tunnel Monitor 1.10.0+ later for speed tests."
gate 9  s_advanced  "Use INTERVAL >= 30."
gate 10 s_write     "Check disk permissions on config/."
gate 11 s_install   "Fix the failing installer step, then re-run from that script."

print -r -- ""
print -r -- "Report written: ${REPORT}"
summary
print -r -- "$fg_bold[green]Setup complete.$reset_color"
print -r -- "Private installs can keep using an existing config/site.env without this wizard."
exit 0
