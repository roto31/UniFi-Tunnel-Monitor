# Pure helpers for the one-TV route test (zsh or bash).
# DNS: dig @127.0.0.1 — dnsmasq on her UDM will not answer the gateway querying itself
# via -b V30_GW / @V30_DNS.

# dns_baseline_verdict <ok 0|1>
# 0 = dig succeeded. Prints reason; returns 0 to continue, 1 to stop before apply.
dns_baseline_verdict() {
  local ok="${1:-1}"
  if [[ "${ok}" -eq 0 ]]; then
    printf '%s\n' "ok"
    return 0
  fi
  printf '%s\n' "DNS is broken already (dig @127.0.0.1 example.com failed before apply)"
  return 1
}

# dns_after_verdict <baseline_ok 0|1> <after_ok 0|1>
# baseline_ok / after_ok: 0 = dig succeeded. FAIL only when baseline passed and after fails.
dns_after_verdict() {
  local base="${1:-1}" after="${2:-1}"
  if [[ "${base}" -ne 0 ]]; then
    printf '%s\n' "skip: baseline DNS was already broken"
    return 0
  fi
  if [[ "${after}" -eq 0 ]]; then
    printf '%s\n' "ok"
    return 0
  fi
  printf '%s\n' "dig @127.0.0.1 worked before apply but failed after"
  return 1
}

# Command that must appear on the failure path after apply (clear + cancel dead-man).
DEADMAN_STOP_CMD='systemctl stop tv-failover-deadman.timer tv-failover-deadman.service'
