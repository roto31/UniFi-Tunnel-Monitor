# macOS dialog helpers for the setup wizard. Source from zsh.
# With TVFO_NO_GUI=1, fall back to terminal prompts.
# Real Cancel = AppleScript error -128 only → return 1.
# Any other osascript failure → TVFO_DIALOG_ERROR set, return 3 (caller FAILs the step).
# Never capture _tvfo_osascript via $() — that would drop TVFO_DIALOG_ERROR (subshell).

TVFO_DIALOG_ERROR=""
typeset -g TVFO_OSA_OUT=""

tvfo_dialogs_use_gui() {
  [[ "${TVFO_NO_GUI:-}" == "1" ]] && return 1
  command -v osascript >/dev/null 2>&1 || return 1
  return 0
}

# True if osascript stderr is a user Cancel (-128).
_tvfo_osascript_is_cancel() {
  local err="${1:-}"
  [[ "${err}" == *"-128"* || "${err}" == *[Uu]"ser canceled"* || "${err}" == *[Uu]"ser cancelled"* ]]
}

# Normalize osascript stdout to a bare button name.
# Handles: "Yes", "Yes\n", "button returned:Yes", "button returned:Yes, gave up:false", whitespace/CR.
_tvfo_button_name() {
  local s="${1:-}"
  s="${s//$'\r'/}"
  s="${s##[[:space:]]#}"
  s="${s%%[[:space:]]#}"
  if [[ "${s}" == [Bb]utton\ returned:* ]]; then
    s="${s#*[Rr]eturned:}"
    s="${s%%,*}"
    s="${s##[[:space:]]#}"
    s="${s%%[[:space:]]#}"
  fi
  print -r -- "${s}"
}

# 0 if affirmative (Yes/OK/Continue), 1 if explicit No, 2 if empty/other.
_tvfo_button_kind() {
  local btn
  btn="$(_tvfo_button_name "${1:-}")"
  case "${(L)btn}" in
    yes|ok|continue) return 0 ;;
    no) return 1 ;;
    *) return 2 ;;
  esac
}

# Run osascript with argv[1..]=strings (no embedding). Sets TVFO_DIALOG_ERROR / TVFO_OSA_OUT.
# Returns: 0 ok, 1 cancel (-128), 3 other error. Do not wrap in command substitution.
_tvfo_osascript() {
  local out errfile rc=0
  TVFO_DIALOG_ERROR=""
  TVFO_OSA_OUT=""
  errfile="$(mktemp -t tvfo-osa.XXXXXX)" || {
    TVFO_DIALOG_ERROR="mktemp failed"
    return 3
  }
  out="$(osascript "$@" 2>"${errfile}")" || rc=$?
  if (( rc == 0 )); then
    rm -f "${errfile}"
    TVFO_OSA_OUT="${out}"
    return 0
  fi
  TVFO_DIALOG_ERROR="$(cat "${errfile}" 2>/dev/null | tr '\n' ' ')"
  rm -f "${errfile}"
  # Real Cancel: AppleScript -128 (often osascript exit 1 with "-128" in stderr; also exit 128).
  if (( rc == 128 )) || _tvfo_osascript_is_cancel "${TVFO_DIALOG_ERROR}"; then
    return 1
  fi
  [[ -n "${TVFO_DIALOG_ERROR}" ]] || TVFO_DIALOG_ERROR="osascript failed (exit ${rc})"
  return 3
}

# ask_text <title> <prompt> <default> → prints answer; 1=cancel, 3=dialog error
ask_text() {
  local title="$1" prompt="$2" default="${3:-}" ans rc
  TVFO_DIALOG_ERROR=""
  if tvfo_dialogs_use_gui; then
    _tvfo_osascript - "${prompt}" "${title}" "${default}" <<'OSA'
on run argv
  set thePrompt to item 1 of argv
  set theTitle to item 2 of argv
  set theDefault to item 3 of argv
  set r to text returned of (display dialog thePrompt with title theTitle default answer theDefault buttons {"Cancel", "OK"} default button "OK" cancel button "Cancel")
  return r
end run
OSA
    rc=$?
    (( rc == 0 )) || return "${rc}"
    printf '%s\n' "${TVFO_OSA_OUT}"
    return 0
  fi
  print -r -- "${title}: ${prompt}" >&2
  if [[ -n "${default}" ]]; then
    print -r -- "[default: ${default}]" >&2
  fi
  if ! read -r ans; then
    return 1
  fi
  if [[ -z "${ans}" ]]; then
    ans="${default}"
  fi
  [[ -n "${ans}" ]] || return 1
  printf '%s\n' "${ans}"
}

# ask_secret <title> <prompt>
ask_secret() {
  local title="$1" prompt="$2" ans rc
  TVFO_DIALOG_ERROR=""
  if tvfo_dialogs_use_gui; then
    _tvfo_osascript - "${prompt}" "${title}" <<'OSA'
on run argv
  set thePrompt to item 1 of argv
  set theTitle to item 2 of argv
  set r to text returned of (display dialog thePrompt with title theTitle default answer "" with hidden answer buttons {"Cancel", "OK"} default button "OK" cancel button "Cancel")
  return r
end run
OSA
    rc=$?
    (( rc == 0 )) || return "${rc}"
    printf '%s\n' "${TVFO_OSA_OUT}"
    return 0
  fi
  print -r -- "${title}: ${prompt}" >&2
  if ! read -rs ans; then
    print -r -- "" >&2
    return 1
  fi
  print -r -- "" >&2
  [[ -n "${ans}" ]] || return 1
  printf '%s\n' "${ans}"
}

# ask_choice <title> <prompt> <item>… [--multi]
ask_choice() {
  local title="$1" prompt="$2" multi=0
  shift 2
  local -a items=()
  while [[ $# -gt 0 ]]; do
    if [[ "$1" == "--multi" ]]; then
      multi=1
      shift
      continue
    fi
    items+=("$1")
    shift
  done
  (( ${#items} )) || return 1
  TVFO_DIALOG_ERROR=""

  if tvfo_dialogs_use_gui; then
    local multi_flag="false" rc
    (( multi )) && multi_flag="true"
    # argv: prompt, title, multi_flag, then items
    _tvfo_osascript - "${prompt}" "${title}" "${multi_flag}" "${items[@]}" <<'OSA'
on run argv
  set thePrompt to item 1 of argv
  set theTitle to item 2 of argv
  set multiFlag to item 3 of argv
  set itemList to {}
  set i to 4
  repeat while i ≤ (count of argv)
    set end of itemList to item i of argv
    set i to i + 1
  end repeat
  set allowMulti to (multiFlag is "true")
  set chosen to choose from list itemList with title theTitle with prompt thePrompt multiple selections allowed allowMulti empty selection allowed false
  if chosen is false then
    error "User canceled." number -128
  end if
  set AppleScript's text item delimiters to linefeed
  return chosen as text
end run
OSA
    rc=$?
    (( rc == 0 )) || return "${rc}"
    printf '%s\n' "${TVFO_OSA_OUT}"
    return 0
  fi

  print -r -- "${title}: ${prompt}" >&2
  local idx=1 i
  for i in "${items[@]}"; do
    print -r -- "  ${idx}) ${i}" >&2
    idx=$((idx + 1))
  done
  if (( multi )); then
    print -r -- "Enter numbers space-separated (order kept):" >&2
  else
    print -r -- "Enter number:" >&2
  fi
  local line
  if ! read -r line; then
    return 1
  fi
  [[ -n "${line}" ]] || return 1
  local -a picks=()
  local n
  for n in ${=line}; do
    if [[ "${n}" =~ ^[0-9]+$ ]] && (( n >= 1 && n <= ${#items} )); then
      picks+=("${items[n]}")
    fi
  done
  (( ${#picks} )) || return 1
  if (( ! multi )) && (( ${#picks} > 1 )); then
    picks=("${picks[1]}")
  fi
  print -l -- "${picks[@]}"
}

# ask_yes <title> <prompt> → 0=Yes/OK/Continue, 1=Cancel/No, 3=osascript error / unexpected button
# Affirmative stdout wins over a bogus non-zero rc (never treat Yes as Cancel).
ask_yes() {
  local title="$1" prompt="$2" rc kind
  TVFO_DIALOG_ERROR=""
  if tvfo_dialogs_use_gui; then
    _tvfo_osascript - "${prompt}" "${title}" <<'OSA'
on run argv
  set thePrompt to item 1 of argv
  set theTitle to item 2 of argv
  set r to button returned of (display dialog thePrompt with title theTitle buttons {"Cancel", "No", "Yes"} default button "Yes" cancel button "Cancel")
  return r
end run
OSA
    rc=$?
    # Prefer parsed button text from stdout over exit code (exact match used to
    # mis-map "button returned:Yes" / whitespace → Cancel).
    _tvfo_button_kind "${TVFO_OSA_OUT}"
    kind=$?
    if (( kind == 0 )); then
      return 0
    fi
    if (( rc == 3 )); then
      return 3
    fi
    if (( rc == 1 )) || (( kind == 1 )); then
      return 1
    fi
    if (( rc == 0 )) && (( kind == 2 )); then
      TVFO_DIALOG_ERROR="unexpected button raw=[${TVFO_OSA_OUT}] (expected Yes/OK/Continue or No)"
      return 3
    fi
    if (( rc == 0 )); then
      return 0
    fi
    return 1
  fi
  print -r -- "${title}: ${prompt} [y/N]" >&2
  local ans
  if ! read -r ans; then
    return 1
  fi
  [[ "${ans}" == [yY] || "${ans}" == [yY][eE][sS] ]]
}

# notify <title> <text>
notify() {
  local title="$1" text="$2" rc
  TVFO_DIALOG_ERROR=""
  if tvfo_dialogs_use_gui; then
    _tvfo_osascript - "${text}" "${title}" <<'OSA'
on run argv
  set theText to item 1 of argv
  set theTitle to item 2 of argv
  display dialog theText with title theTitle buttons {"OK"} default button "OK"
  return "OK"
end run
OSA
    rc=$?
    # OK-only dialog: treat cancel-equivalent as soft success; hard errors still 3
    (( rc == 3 )) && return 3
    return 0
  fi
  print -r -- "${title}: ${text}" >&2
  if [[ "${TVFO_NO_GUI:-}" == "1" ]]; then
    return 0
  fi
  print -r -- "(press Enter)" >&2
  read -r _ || true
}
