#!/usr/bin/env bash
# Builds and launches GDBUIApp, passing every argument through.
# Usage: scripts/run.sh [app options]       (scripts/run.sh --help lists them)
# Environment: CONFIG=debug|release (default debug), NO_BUILD=1 to skip the build.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
CONFIG="${CONFIG:-debug}"

if [[ "${NO_BUILD:-0}" != "1" ]]; then
  swift build --package-path "${REPO_ROOT}" -c "${CONFIG}" --product GDBUIApp
fi

BIN_DIR="$(swift build --package-path "${REPO_ROOT}" -c "${CONFIG}" --show-bin-path)"
BIN_PATH="${BIN_DIR}/GDBUIApp"

if [[ ! -x "${BIN_PATH}" ]]; then
  echo "Error: GDBUIApp binary not found at ${BIN_PATH}" >&2
  exit 1
fi

exec "${BIN_PATH}" "$@"
