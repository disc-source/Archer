#!/usr/bin/env bash
# Launches GDBUIApp connected to the built-in mock backend.
# Usage: scripts/run_mock.sh [arm|x86|<fixture-id>] [app options]
#   e.g. scripts/run_mock.sh x86 --syntax att
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

ARGS=(--mock --backend mock)

if [[ $# -gt 0 && "${1}" != -* ]]; then
  case "${1}" in
    x86|x86_64|x86-64|x64)
      ARGS+=(--fixture x86_64-kernel-paging)
      ;;
    arm|arm64|aarch64)
      ARGS+=(--fixture aarch64-kernel-boot)
      ;;
    *)
      ARGS+=(--fixture "${1}")
      ;;
  esac
  shift
fi

exec "${SCRIPT_DIR}/run.sh" "${ARGS[@]}" "$@"
