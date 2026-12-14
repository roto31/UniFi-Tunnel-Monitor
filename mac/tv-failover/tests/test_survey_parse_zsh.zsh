#!/bin/zsh
# zsh nosplit: parsers must not rely on IFS word splitting.
emulate -L zsh
setopt pipe_fail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SURVEY="${ROOT}/mac/udm-survey.zsh"
FIX="${ROOT}/tests/fixtures"
SURVEY_LIB_ONLY=1
# shellcheck disable=SC1090
source "${SURVEY}"
got="$(parse_tv_vlan "${FIX}/ip-o-addr.txt")" || {
  print -u2 "FAIL  zsh parse_tv_vlan exited $?"
  exit 1
}
want="br30 192.0.2.0/24 192.0.2.1"
if [[ "${got}" != "${want}" ]]; then
  print -u2 "FAIL  zsh parse_tv_vlan got '${got}' want '${want}'"
  exit 1
fi
print -r -- "PASS  zsh parse_tv_vlan under emulate -L zsh (${got})"
exit 0
