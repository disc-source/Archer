#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

ARGS=(--backend lldb-dap)

# Optional first positional arg: path to local Mach-O executable (e.g. ./scripts/run_lldb.sh ./hello)
if [[ $# -gt 0 && "${1}" != -* ]]; then
  PROG_PATH="${1}"
  if [[ -e "${PROG_PATH}" ]]; then
    PROG_DIR="$(cd "$(dirname "${PROG_PATH}")" && pwd)"
    PROG_PATH="${PROG_DIR}/$(basename "${PROG_PATH}")"
  fi
  ARGS+=(--exec "${PROG_PATH}")
  shift
fi

if [[ -n "${EXEC:-${PROGRAM:-}}" ]]; then
  ARGS+=(--exec "${EXEC:-${PROGRAM}}")
fi
if [[ -n "${PROGRAM_ARGS:-}" ]]; then
  ARGS+=(--args "${PROGRAM_ARGS}")
fi
if [[ -n "${LLDB_BIN:-}" ]]; then
  ARGS+=(--lldb "${LLDB_BIN}")
fi
if [[ -n "${CWD:-}" ]]; then
  ARGS+=(--cwd "${CWD}")
fi

exec "${SCRIPT_DIR}/run.sh" "${ARGS[@]}" "$@"
