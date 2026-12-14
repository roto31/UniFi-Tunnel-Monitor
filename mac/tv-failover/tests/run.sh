#!/usr/bin/env bash
# Run companion tests with Homebrew bash 5 when available.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export TVFO_ROOT="$ROOT"

BASH5="${BASH5:-}"
if [[ -z "${BASH5}" ]]; then
  if [[ -x /opt/homebrew/bin/bash ]]; then
    BASH5=/opt/homebrew/bin/bash
  else
    BASH5="$(command -v bash)"
  fi
fi

filter="${1:-}"
fail=0
shopt -s nullglob
for t in tests/test_*.sh tests/test_*.zsh; do
  base="$(basename "$t")"
  base="${base%.*}"
  if [[ -n "${filter}" && "${base}" != "${filter}" && "${base}" != "test_${filter}" ]]; then
    continue
  fi
  echo "==> ${t}"
  if [[ "${t}" == *.zsh ]]; then
    if zsh "${t}"; then echo "PASS ${base}"; else echo "FAIL ${base}"; fail=1; fi
  else
    if "${BASH5}" "${t}"; then echo "PASS ${base}"; else echo "FAIL ${base}"; fail=1; fi
  fi
done
exit "${fail}"
