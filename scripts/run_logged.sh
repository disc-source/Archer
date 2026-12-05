#!/usr/bin/env bash
# Launches GDBUIApp with backend wire logging (--log-traffic) on, passing every argument through.
# Usage: scripts/run_logged.sh [app options]
#   e.g. scripts/run_logged.sh --backend gdb-mi3 --port 1234
# Environment: same as run.sh (CONFIG, NO_BUILD).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

exec "${SCRIPT_DIR}/run.sh" --log-traffic "$@"
