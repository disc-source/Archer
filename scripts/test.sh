#!/usr/bin/env bash
# Runs every unit-test target with the local XCTest runner (no Xcode required).
# Usage: scripts/test.sh [filter...]   e.g. scripts/test.sh Registers
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

TARGETS=(DebuggerCoreTests DebuggerUITests BackendMockTests BackendGDBMI3Tests BackendLLDBTests)

status=0
for target in "${TARGETS[@]}"; do
  swift run --quiet "${target}" "$@" || status=1
done
exit "${status}"
