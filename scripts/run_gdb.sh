#!/usr/bin/env bash
# Launches GDBUIApp connected to a GDB remote stub (QEMU -s / gdbserver) over TCP.
# Usage: scripts/run_gdb.sh [[host:]port] [app options]
#   e.g. scripts/run_gdb.sh 1234 --symbol-file-path build/kernel.elf --arch x86_64
#        scripts/run_gdb.sh 192.168.1.20:3333
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

ARGS=(--backend gdb-mi3 --transport tcp)

if [[ $# -gt 0 && "${1}" != -* ]]; then
  if [[ "${1}" == *:* ]]; then
    ARGS+=(--host "${1%:*}" --port "${1##*:}")
  else
    ARGS+=(--port "${1}")
  fi
  shift
fi

exec "${SCRIPT_DIR}/run.sh" "${ARGS[@]}" "$@"
