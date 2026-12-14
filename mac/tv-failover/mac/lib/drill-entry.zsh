# Pure helpers for drill entry (zsh or bash).

# exit_node_entry_action <status_line>
# Prints: continue | bootstrap | fail
# continue  = already mode=tailscale
# bootstrap = mode=normal → arm dead-man, set home-wan flag, wait for switch
# fail      = anything else
exit_node_entry_action() {
  local st="${1:-}"
  if printf '%s' "${st}" | grep -q 'mode=tailscale'; then
    printf 'continue\n'
    return 0
  fi
  if printf '%s' "${st}" | grep -q 'mode=normal'; then
    printf 'bootstrap\n'
    return 0
  fi
  printf 'fail\n'
  return 1
}

# exit_node_has_primary <status_line> <primary_ip> → 0 if status mentions primary
exit_node_has_primary() {
  local st="${1:-}" primary="${2:-}"
  [[ -n "${primary}" ]] || return 1
  printf '%s' "${st}" | grep -Fq -- "${primary}"
}
