#!/bin/zsh
# Uninstall the TV failover daemon.
#   zsh mac/udm-uninstall.zsh [--with-tailscale] [--config <file>]
# Without --with-tailscale: stop/remove the failover daemon only; keep the guard unit.
# With --with-tailscale: also guard.sh down, remove guard unit, uninstall Tailscale.
emulate -L zsh
setopt pipe_fail
autoload -U colors && colors

TVFO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="${TVFO_ROOT}/config/site.env"
WITH_TS=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --config) CONFIG="$2"; shift 2 ;;
    --with-tailscale) WITH_TS=1; shift ;;
    --help|-h)
      print -r -- "Usage: zsh $0 [--with-tailscale] [--config <file>]"
      exit 0
      ;;
    *) print -r -- "Unknown arg: $1" >&2; exit 2 ;;
  esac
done

STAMP=$(date +%Y%m%d%H%M%S)
REPORT="$HOME/Downloads/udm-failover-uninstall-${STAMP}.txt"
WORK=$(mktemp -d /tmp/tvfo-uninst.XXXXXX) || exit 1
LOG=$WORK/step.log

STEPS=(
  "SSH to gateway"
  "Stop failover daemon"
  "force-normal"
  "Remove failover unit"
  "Optional: remove Tailscale + guard"
  "Verify routes"
)

source "${TVFO_ROOT}/mac/lib/gates.zsh"

UDM="" TUNNEL_PEER=""

load_site_env() {
  [[ -f "${CONFIG}" ]] || return 1
  set -a
  # shellcheck disable=SC1090
  source "${CONFIG}"
  set +a
}

remote() { "${SSH[@]}" "$@"; }

s_ssh() {
  load_site_env || { print -r -- "Missing ${CONFIG}" >>$LOG; return 1; }
  [[ -n "${UDM:-}" && "${UDM}" != REPLACE_WITH_* ]] || { print -r -- "Set UDM" >>$LOG; return 1; }
  tvfo_ssh_setup "${UDM}"
  if ! remote true >>$LOG 2>&1; then
    print -r -- "SSH failed" >>$LOG
    return 1
  fi
  DONE+=("SSH root@${UDM}")
}

s_stop() {
  remote "systemctl stop tv-failover.service 2>/dev/null; systemctl disable tv-failover.service 2>/dev/null; true" >>$LOG 2>&1
  DONE+=("tv-failover.service stopped/disabled")
}

s_force() {
  remote "/data/tv-failover/failover.sh force-normal" >>$LOG 2>&1 || {
    print -r -- "force-normal failed" >>$LOG
    return 1
  }
  DONE+=("force-normal")
}

s_rm_unit() {
  remote "rm -f /etc/systemd/system/tv-failover.service && systemctl daemon-reload" >>$LOG 2>&1 || return 1
  DONE+=("tv-failover.service removed")
}

s_optional_ts() {
  if (( ! WITH_TS )); then
    print -r -- "Keeping guard unit and Tailscale (--with-tailscale not set)" >>$LOG
    DONE+=("guard + Tailscale kept")
    return 0
  fi
  remote "systemctl stop tv-failover-guard.service 2>/dev/null; systemctl disable tv-failover-guard.service 2>/dev/null; /data/tv-failover/guard.sh down; rm -f /etc/systemd/system/tv-failover-guard.service; systemctl daemon-reload" >>$LOG 2>&1 || {
    print -r -- "guard removal failed" >>$LOG
    return 1
  }
  remote "test -x /data/tailscale/manage.sh && /data/tailscale/manage.sh uninstall; tailscale logout 2>/dev/null; true" >>$LOG 2>&1
  DONE+=("guard down + Tailscale uninstall attempted")
}

s_verify() {
  remote "iptables-save | grep -F tv-failover || true" >$WORK/ipt.txt 2>>$LOG
  if grep -q tv-failover $WORK/ipt.txt; then
    print -r -- "tv-failover iptables rules still present" >>$LOG
    cat $WORK/ipt.txt >>$LOG
    return 1
  fi
  if (( WITH_TS )); then
    remote "ip -4 rule show pref 5260; ip -4 rule show pref 5280; ip -4 rule show pref 5199" >$WORK/rules.txt 2>>$LOG
    if grep -q . $WORK/rules.txt; then
      print -r -- "expected prefs 5199/5260/5280 gone with --with-tailscale" >>$LOG
      cat $WORK/rules.txt >>$LOG
      return 1
    fi
  else
    remote "/data/tv-failover/guard.sh check" >>$LOG 2>&1 || {
      print -r -- "guard should still pass when Tailscale is kept" >>$LOG
      return 1
    }
  fi
  local peer="${TUNNEL_PEER:-}"
  if [[ -n "${peer}" ]]; then
    remote ping -c 2 -W 3 "${peer}" >>$LOG 2>&1 || {
      print -r -- "tunnel ping failed after uninstall" >>$LOG
      return 1
    }
  fi
  DONE+=("verify ok (backups under /data/tv-failover/backup-* kept)")
}

mkdir -p "$HOME/Downloads"
: > "${REPORT}"
print -r -- "TV failover uninstall ${STAMP} with_tailscale=${WITH_TS}" >>"${REPORT}"

trap 'tvfo_ssh_cleanup; rm -rf $WORK' EXIT
trap 'exit 130' INT TERM

load_site_env || true
print -r -- "$fg_bold[cyan]TV failover: uninstall$reset_color"
print -r -- "Report: ${REPORT}"
(( WITH_TS )) && print -r -- "Will also remove guard + Tailscale." || print -r -- "Keeping guard + Tailscale."

gate 1 s_ssh         "Add this Mac's SSH key to root on the gateway."
gate 2 s_stop        "systemctl stop/disable tv-failover.service"
gate 3 s_force       "/data/tv-failover/failover.sh force-normal"
gate 4 s_rm_unit     "Remove /etc/systemd/system/tv-failover.service"
gate 5 s_optional_ts "With --with-tailscale: guard.sh down and Tailscale uninstall."
gate 6 s_verify      "No tv-failover iptables; tunnel ping; guard remains unless --with-tailscale."

print -r -- ""
print -r -- "Report written: ${REPORT}"
summary
print -r -- "$fg_bold[green]Uninstall complete.$reset_color"
exit 0
