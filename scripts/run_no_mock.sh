#!/usr/bin/env bash
# Launches GDBUIApp with only the real backends (GDB, LLDB): any --mock argument is dropped,
# every other argument is passed through.
# Usage: scripts/run_no_mock.sh [app options]
#   e.g. scripts/run_no_mock.sh --backend gdb-mi3 --port 1234
# Environment: same as run.sh (CONFIG, NO_BUILD).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

ARGS=()
for arg in "$@"; do
  [[ "${arg}" == "--mock" ]] || ARGS+=("${arg}")
done

exec "${SCRIPT_DIR}/run.sh" ${ARGS[@]+"${ARGS[@]}"}
