# Shared Mac gate/summary framework (zsh). Source after STEPS is set.
# Usage: gate <n> <fn> "<repair>"; summary
# Gate function return: 0 PASS, 2 WARN (continue), else FAIL (stop).
# Stderr is captured into $LOG; shell errors in the log fail the gate.

autoload -U colors && colors

: "${WORK:=$(mktemp -d /tmp/tvfo.XXXXXX)}"
: "${LOG:=${WORK}/step.log}"
typeset -ga RESULT DONE SSH
typeset -ga STEPS
typeset -g TVFO_CURRENT_GATE=0

if (( ${#RESULT} == 0 )); then
  integer _gi
  for _gi in {1..${#STEPS}}; do RESULT[_gi]="NOT RUN"; done
fi

tvfo_log_has_shell_error() {
  [[ -s $LOG ]] || return 1
  grep -Eq 'bad floating point constant|bad math expression|bad option:|command not found|syntax error|parse error near' $LOG
}

summary() {
  print -r -- ""
  print -r -- "$fg_bold[cyan]=============== SUMMARY ===============$reset_color"
  local i c
  for i in {1..${#STEPS}}; do
    case ${RESULT[i]:-NOT RUN} in
      PASS) c=$fg_bold[green] ;;
      FAIL) c=$fg_bold[red] ;;
      CANCELLED) c=$fg_bold[yellow] ;;
      *)    c=$fg[yellow] ;;
    esac
    printf '%2d  %-44s %s%s%s\n' $i "$STEPS[i]" "$c" "$RESULT[i]" "$reset_color"
  done
  if (( ${#DONE} )); then
    print -r -- ""
    print -r -- "$fg_bold[cyan]Completed so far:$reset_color"
    print -l -- "  - "${^DONE}
  fi
  if [[ -n "${REPORT:-}" ]]; then
    {
      print -r -- ""
      print -r -- "=============== SUMMARY ==============="
      for i in {1..${#STEPS}}; do
        printf '%2d  %-44s %s\n' $i "$STEPS[i]" "${RESULT[i]:-NOT RUN}"
      done
      if (( ${#DONE} )); then
        print -r -- ""
        print -r -- "Completed so far:"
        print -l -- "  - "${^DONE}
      fi
    } >> "${REPORT}"
  fi
}

tvfo_gate_fail() {
  local n=$1 fix=$2
  RESULT[n]=FAIL
  print -r -- "$fg_bold[red]    FAILED: $STEPS[n]$reset_color"
  print -r -- "$fg[yellow]--- Diagnostic output ---$reset_color"
  [[ -s $LOG ]] && cat $LOG || print -r -- "(no output captured)"
  print -r -- "$fg_bold[yellow]--- To repair ---$reset_color"
  print -r -- "$fix"
  if [[ -n "${REPORT:-}" ]]; then
    {
      print -r -- "FAILED step ${n}: ${STEPS[n]}"
      [[ -s $LOG ]] && cat $LOG
      print -r -- "repair: ${fix}"
    } >> "${REPORT}"
  fi
  summary
  exit 1
}

# gate <number> <function> "<repair>"
gate() {
  local n=$1 fn=$2 fix=$3 rc=0
  TVFO_CURRENT_GATE=$n
  print -r -- ""
  print -r -- "$fg_bold[blue]--> Step $n: $STEPS[n]$reset_color"
  : > $LOG
  $fn 2>>$LOG
  rc=$?
  if tvfo_log_has_shell_error; then
    print -r -- "shell error in step log — refusing PASS" >>$LOG
    TVFO_CURRENT_GATE=0
    tvfo_gate_fail "$n" "$fix"
  fi
  if (( rc == 0 )); then
    RESULT[n]=PASS
    TVFO_CURRENT_GATE=0
    print -r -- "$fg_bold[green]    PASS$reset_color"
  elif (( rc == 2 )); then
    RESULT[n]=WARN
    TVFO_CURRENT_GATE=0
    print -r -- "$fg_bold[yellow]    WARN: $STEPS[n]$reset_color"
    print -r -- "$fg[yellow]--- Diagnostic output ---$reset_color"
    [[ -s $LOG ]] && cat $LOG || print -r -- "(no output captured)"
    print -r -- "$fg_bold[yellow]--- To repair ---$reset_color"
    print -r -- "$fix"
    if [[ -n "${REPORT:-}" ]]; then
      {
        print -r -- "WARN step ${n}: ${STEPS[n]}"
        [[ -s $LOG ]] && cat $LOG
        print -r -- "repair: ${fix}"
      } >> "${REPORT}"
    fi
  else
    TVFO_CURRENT_GATE=0
    tvfo_gate_fail "$n" "$fix"
  fi
}

tvfo_ssh_setup() {
  local udm="$1"
  SSH=(ssh -o ControlMaster=auto -o ControlPath=$WORK/cm -o ControlPersist=600
       -o ConnectTimeout=10 -o BatchMode=yes -o StrictHostKeyChecking=accept-new "root@${udm}")
}

tvfo_ssh_cleanup() {
  [[ -S $WORK/cm ]] && ${SSH[@]} -O exit >/dev/null 2>&1 || true
}
