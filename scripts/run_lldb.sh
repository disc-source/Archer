#!/usr/bin/env bash
# Launches a macOS executable under LLDB (lldb-dap) in GDBUIApp.
# Usage: scripts/run_lldb.sh <program> [app options]
#   e.g. scripts/run_lldb.sh .build/debug/hello --executable-args "a b" --no-stop-on-entry
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

ARGS=(--backend lldb-dap)

if [[ $# -gt 0 && "${1}" != -* ]]; then
  PROGRAM="${1}"
  if [[ ! -e "${PROGRAM}" ]]; then
    echo "Error: program not found: ${PROGRAM}" >&2
    exit 1
  fi
  # Absolute, since the app resolves paths against its own working directory.
  PROGRAM="$(cd "$(dirname "${PROGRAM}")" && pwd)/$(basename "${PROGRAM}")"
  ARGS+=(--executable-path "${PROGRAM}")
  shift
fi

exec "${SCRIPT_DIR}/run.sh" "${ARGS[@]}" "$@"
