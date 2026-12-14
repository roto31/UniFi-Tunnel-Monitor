#!/usr/bin/env bash
# Parse `ip rule show` on the Mac (bash 3.2+ / zsh). No awk over SSH.
# check_ts_rule_order <file> → prints ok (exit 0) or fail: <reason> (exit 1)

GUARD_PREF="${GUARD_PREF:-5260}"
ANCHOR_PREF="${ANCHOR_PREF:-5280}"
TS_TABLE="${TS_TABLE:-52}"

_tvfo_rule_pref() {
  local line="$1" p
  p="${line%%:*}"
  p="${p#"${p%%[![:space:]]*}"}"
  p="${p%"${p##*[![:space:]]}"}"
  printf '%s' "${p}"
}

_tvfo_rule_rest() {
  local line="$1"
  printf '%s' "${line#*:}"
}

check_ts_rule_order() {
  local file="$1"
  local line pref rest has_guard=0 has_anchor=0 catchall=""
  [[ -f "${file}" ]] || { echo "fail: missing rule file"; return 1; }
  while IFS= read -r line || [[ -n "${line}" ]]; do
    [[ -n "${line}" ]] || continue
    pref="$(_tvfo_rule_pref "${line}")"
    rest="$(_tvfo_rule_rest "${line}")"
    [[ "${pref}" =~ ^[0-9]+$ ]] || continue

    if [[ "${pref}" -eq "${GUARD_PREF}" ]] && printf '%s' "${rest}" | grep -q 'goto'; then
      has_guard=1
    fi
    if [[ "${pref}" -eq "${ANCHOR_PREF}" ]] && printf '%s' "${rest}" | grep -q 'nop'; then
      has_anchor=1
    fi

    printf '%s' "${rest}" | grep -Eq "lookup[[:space:]]+${TS_TABLE}([[:space:]]|$)" || continue

    if printf '%s' "${rest}" | grep -Eq '[[:space:]]to[[:space:]]'; then
      if [[ "${pref}" -lt "${GUARD_PREF}" ]]; then
        if ! printf '%s' "${rest}" | grep -Eq 'to[[:space:]]+100\.64\.0\.0/10|to[[:space:]]+fd7a:115c:a1e0::/48'; then
          echo "fail: pref ${pref} lookup ${TS_TABLE} is not limited to the tailnet"
          return 1
        fi
      fi
    else
      catchall="${pref}"
      if [[ "${pref}" -le "${GUARD_PREF}" || "${pref}" -ge "${ANCHOR_PREF}" ]]; then
        echo "fail: catch-all lookup ${TS_TABLE} pref ${pref} is not between ${GUARD_PREF} and ${ANCHOR_PREF}"
        return 1
      fi
    fi
  done < "${file}"

  if [[ "${has_guard}" -ne 1 ]]; then
    echo "fail: missing guard pref ${GUARD_PREF} (goto ${ANCHOR_PREF})"
    return 1
  fi
  if [[ "${has_anchor}" -ne 1 ]]; then
    echo "fail: missing anchor pref ${ANCHOR_PREF} nop"
    return 1
  fi
  if [[ -z "${catchall}" ]]; then
    echo "fail: missing catch-all lookup ${TS_TABLE} (no to)"
    return 1
  fi
  echo ok
}
