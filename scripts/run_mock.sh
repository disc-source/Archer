#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

ARGS=(--backend mock)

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
