#!/usr/bin/env bash
# Builds a showcase program and launches Archer debugging it under LLDB.
# Usage: TestAssets/debug_lldb.sh <c|cpp|rust|swift> [app options]
#   e.g. TestAssets/debug_lldb.sh rust
#        TestAssets/debug_lldb.sh c --executable-args "one two" --run-to checksum
# Environment: run.sh's NO_BUILD / CONFIG.
set -euo pipefail

ASSETS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${ASSETS}/.." && pwd)"
LANGUAGE="${1:-}"
[[ $# -gt 0 ]] && shift

case "${LANGUAGE}" in
  c|cpp|rust|swift) ;;
  *) echo "Usage: $0 <c|cpp|rust|swift> [app options]" >&2; exit 2 ;;
esac

PROGRAM="${ASSETS}/build/showcase-${LANGUAGE}"
"${ASSETS}/build.sh" "${LANGUAGE}" >/dev/null

exec "${REPO_ROOT}/scripts/run_lldb.sh" "${PROGRAM}" --cwd "${ASSETS}" "$@"
