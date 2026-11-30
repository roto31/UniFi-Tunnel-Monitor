#!/bin/zsh
# Keeps the far-end No-IP record current from this Mac, using Ubiquiti's cloud API.
# Usage: zsh noip-mac.zsh install|status|remove
emulate -L zsh
setopt pipe_fail
autoload -U colors && colors

MODE=${1:-status}
DIR="$HOME/Library/Application Support/noip-farend"
LABEL=com.ruter.noip-farend
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG="$HOME/Library/Logs/noip-farend.log"
OUT=
typeset -a RESULTS DONE

summary() {
  print "\n$fg_bold[cyan]PASS/FAIL SUMMARY$reset_color"
  local x
  for x in $RESULTS; do
    if [[ $x == PASS* ]]; then print "$fg[green]$x$reset_color"; else print "$fg[red]$x$reset_color"; fi
  done
  print "$fg[cyan]Completed:$reset_color ${(j:, :)DONE:-none}"
}

gate() {
  print "\n$fg_bold[blue]>> $1$reset_color"
  if $3; then
    print -r -- "$OUT"; RESULTS+="PASS  $1"; DONE+="$1"
  else
    print "$fg_bold[red]FAILED: $1$reset_color"
    print "$fg[yellow]Diagnostics:$reset_color"; print -r -- "$OUT"
    print "$fg[yellow]Repair:$reset_color $2"
    RESULTS+="FAIL  $1"; summary
    print "$fg_bold[red]OVERALL: FAIL$reset_color"; exit 1
  fi
}

s_tools() { OUT=$(command -v curl dig launchctl && /usr/bin/env python3 -I -c 'print("python3 OK")' 2>&1) }

s_secrets() {
  local key user pass mail host console p
  read "host?Far-end DDNS hostname: "
  read "console?Far-end console name in UniFi Site Manager: "
  read -s "key?Site Manager API key: "; print
  read "user?No-IP DDNS Key username: "
  read -s "pass?No-IP DDNS Key password: "; print
  read "mail?Your contact email (sent to No-IP): "
  OUT="A value was blank"
  [[ -n $host && -n $console && -n $key && -n $user && -n $pass && $mail == ?*@?*.?* ]] || return 1
  p=${pass//\\/\\\\}; p=${p//\"/\\\"}
  mkdir -p "$DIR" && chmod 700 "$DIR" || return 1
  ( umask 077
    print -r -- "header = \"X-API-KEY: $key\"" > "$DIR/ui.curl"
    print -r -- "user = \"$user:$p\"" > "$DIR/noip.curl"
    print -r -- "$mail" > "$DIR/contact"
    print -r -- "$host" > "$DIR/host"
    print -r -- "$console" > "$DIR/console" ) || return 1
  rm -f "$DIR/hold" "$DIR/sent"
  OUT="Saved, readable only by you"
}

s_script() {
  cat > "$DIR/update.zsh" <<'RUN' || return 1
#!/bin/zsh
DIR="$HOME/Library/Application Support/noip-farend"
HOST=$(<"$DIR/host")
CONSOLE=$(<"$DIR/console")
say() { print -r -- "$(date '+%F %T') $*" }
note() { osascript -e "display notification \"$1\" with title \"No-IP far end\"" >/dev/null 2>&1 }
fail() { say "FAILED: $*"; exit 1 }

if [[ -f $DIR/hold ]]; then
  # Server trouble clears after 30 minutes. Account errors need a reinstall.
  if grep -q '^911' "$DIR/hold" && [[ -n $(find "$DIR/hold" -mmin +30) ]]; then rm -f "$DIR/hold"
  else fail "on hold: $(<$DIR/hold)"; fi
fi

JSON=$(curl -sS --fail-with-body -m 30 -K "$DIR/ui.curl" 'https://api.ui.com/v1/hosts') || fail "Ubiquiti API call"
IP=$(print -r -- "$JSON" | CONSOLE=$CONSOLE python3 -I -c '
import ipaddress, json, os, sys
for h in json.load(sys.stdin).get("data", []):
    rs = h.get("reportedState") or {}
    if os.environ["CONSOLE"] in (rs.get("name"), rs.get("hostname")):
        a = ipaddress.ip_address(h.get("ipAddress", ""))
        if a.version == 4 and a.is_global:
            print(a); sys.exit(0)
sys.exit(1)
') || fail "no public IPv4 for $CONSOLE"
# Tunnel Monitor reads this file; its age shows the updater is alive.
( umask 022; print -r -- $IP > "$DIR/current-ip.tmp" && mv -f "$DIR/current-ip.tmp" "$DIR/current-ip" )

DNS=$(dig +short A $HOST @1.1.1.1 | tail -1)
if [[ $1 != --force ]]; then
  [[ $DNS == $IP ]] && { say "OK unchanged: $IP"; exit 0 }
  # Just sent this one: give DNS time before sending again.
  [[ $IP == $(cat "$DIR/sent" 2>/dev/null) && -z $(find "$DIR/sent" -mmin +30) ]] && { say "Waiting for DNS: $IP"; exit 0 }
fi

REPLY=$(curl -sS -m 30 -K "$DIR/noip.curl" -A "HomeLab noip-farend/1.0 $(<$DIR/contact)" "https://dynupdate.no-ip.com/nic/update?hostname=$HOST&myip=$IP" | tr -d '\r')
case $REPLY in
  good*|nochg*) print $IP > "$DIR/sent"; say "OK No-IP accepted: $REPLY"
    if [[ $DNS != $IP ]]; then note "🟢 Far end updated to $IP"; fi ;;
  badauth*|nohost*|badagent*|abuse*|'!donator'*|911*) print -r -- "$REPLY" > "$DIR/hold"
    note "🔴 No-IP refused: $REPLY"; fail "No-IP refused: $REPLY" ;;
  *) fail "unexpected reply: ${REPLY:-none}" ;;
esac
RUN
  OUT=$(zsh -n "$DIR/update.zsh" 2>&1 && echo "Updater installed")
}

s_first() { OUT=$(zsh "$DIR/update.zsh" --force 2>&1) }

s_agent() {
  mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs" || return 1
  cat > "$PLIST" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>/bin/zsh</string><string>$DIR/update.zsh</string></array>
  <key>StartInterval</key><integer>300</integer>
  <key>RunAtLoad</key><true/>
  <key>StandardOutPath</key><string>$LOG</string>
  <key>StandardErrorPath</key><string>$LOG</string>
</dict></plist>
P
  launchctl bootout gui/$UID/$LABEL >/dev/null 2>&1
  OUT=$(plutil -lint "$PLIST" 2>&1 && launchctl bootstrap gui/$UID "$PLIST" 2>&1 && launchctl print gui/$UID/$LABEL 2>&1 | head -5)
}

s_status() {
  OUT=$(launchctl print gui/$UID/$LABEL 2>&1 | grep -E 'state|last exit'; tail -10 "$LOG" 2>&1)
  launchctl print gui/$UID/$LABEL >/dev/null 2>&1 && [[ ! -f $DIR/hold && $(tail -1 "$LOG" 2>/dev/null) != *FAILED* ]]
}

s_remove() {
  launchctl bootout gui/$UID/$LABEL >/dev/null 2>&1
  OUT=$(rm -f "$PLIST" && rm -rf "$DIR" && echo "Removed (log kept at $LOG)")
}

case $MODE in
  install)
    gate "Required tools" "Run: xcode-select --install" s_tools
    gate "Save keys" "Rerun and fill in every value." s_secrets
    gate "Install updater" "Rerun install." s_script
    gate "First update" "Check both keys and that the DDNS Key covers the far hostname, then rerun install." s_first
    gate "Start 5-minute schedule" "Run this in Terminal on the Mac itself (not over SSH), then rerun install." s_agent ;;
  status) gate "Updater healthy" "zsh ~/Downloads/noip-mac.zsh install" s_status ;;
  remove) gate "Remove updater" "Rerun remove." s_remove ;;
  *) print "Use install, status or remove"; exit 1 ;;
esac
summary
print "$fg_bold[green]OVERALL: PASS$reset_color"
