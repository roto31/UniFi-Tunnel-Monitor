# Tailscale login-state helpers (read-only). Source from zsh.
# tvfo_ts_login_from_json <file> → sets TVFO_TS_BACKEND_STATE, TVFO_TS_SELF_HOST
# Returns 0 if BackendState is Running and Self host is non-empty.

TVFO_TS_BACKEND_STATE=""
TVFO_TS_SELF_HOST=""

tvfo_ts_login_from_json() {
  local file="${1:-}" out
  TVFO_TS_BACKEND_STATE=""
  TVFO_TS_SELF_HOST=""
  [[ -n "${file}" && -f "${file}" ]] || return 1
  out="$(python3 - "${file}" <<'PY'
import json, sys
path = sys.argv[1]
try:
    d = json.load(open(path))
except Exception:
    print("\t")
    raise SystemExit(0)
state = d.get("BackendState") or ""
self = d.get("Self") or {}
host = (self.get("HostName") or "").strip()
if not host:
    dns = (self.get("DNSName") or "").rstrip(".")
    host = dns.split(".")[0] if dns else ""
print("%s\t%s" % (state, host))
PY
)" || return 1
  TVFO_TS_BACKEND_STATE="${out%%$'\t'*}"
  TVFO_TS_SELF_HOST="${out#*$'\t'}"
  [[ "${TVFO_TS_BACKEND_STATE}" == "Running" && -n "${TVFO_TS_SELF_HOST}" ]]
}
