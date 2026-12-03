#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

ARGS=(--backend gdb-mi3)

if [[ -n "${GDB_BIN:-}" ]]; then
  ARGS+=(--gdb "${GDB_BIN}")
fi
if [[ -n "${TARGET:-}" ]]; then
  ARGS+=(--target "${TARGET}")
fi
if [[ -n "${HOST:-}" ]]; then
  ARGS+=(--host "${HOST}")
fi
if [[ -n "${PORT:-}" ]]; then
  ARGS+=(--port "${PORT}")
fi
if [[ -n "${ELF:-${SYMBOLS:-}}" ]]; then
  ARGS+=(--elf "${ELF:-${SYMBOLS}}")
fi
if [[ -n "${ARCH:-}" ]]; then
  ARGS+=(--arch "${ARCH}")
fi
if [[ -n "${SSH_TARGET:-}" ]]; then
  ARGS+=(--ssh "${SSH_TARGET}")
fi

exec "${SCRIPT_DIR}/run.sh" "${ARGS[@]}" "$@"
