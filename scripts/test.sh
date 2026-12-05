#!/usr/bin/env bash
# Runs every unit-test target with the local XCTest runner (no Xcode required).
# The targets are the `*Tests` executables declared in Package.swift.
# Usage: scripts/test.sh [filter...]   e.g. scripts/test.sh Registers
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

TARGETS=()
while IFS= read -r target; do
  TARGETS+=("${target}")
done < <(grep -oE 'name: "[A-Za-z0-9]+Tests"' Package.swift | sed -E 's/name: "(.*)"/\1/')

if [[ ${#TARGETS[@]} -eq 0 ]]; then
  echo "Error: no *Tests targets found in Package.swift" >&2
  exit 1
fi

status=0
for target in "${TARGETS[@]}"; do
  swift run --quiet "${target}" "$@" || status=1
done
exit "${status}"
