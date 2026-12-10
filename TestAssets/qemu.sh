#!/usr/bin/env bash
# Boots a test kernel in QEMU, paused at reset, with the GDB stub listening on TCP.
# Serial output goes to this terminal; quit QEMU with Ctrl-C.
# Usage: TestAssets/qemu.sh <aarch64|x86_64> [extra qemu args]
# Environment: PORT (default 1234), SERIAL (default stdio, e.g. file:/tmp/serial.log),
#              NO_PAUSE=1 to start running instead of waiting for the debugger.
set -euo pipefail

ASSETS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ARCH="${1:-}"
[[ $# -gt 0 ]] && shift
PORT="${PORT:-1234}"
SERIAL="${SERIAL:-stdio}"

case "${ARCH}" in
  aarch64) QEMU=(qemu-system-aarch64 -M virt -cpu cortex-a72 -m 128M) ;;
  x86_64)  QEMU=(qemu-system-x86_64 -m 128M) ;;
  *) echo "Usage: $0 <aarch64|x86_64> [extra qemu args]" >&2; exit 2 ;;
esac

if ! command -v "${QEMU[0]}" >/dev/null; then
  echo "Error: ${QEMU[0]} not found (brew install qemu)" >&2
  exit 1
fi

KERNEL="${ASSETS}/build/kernel-${ARCH}.elf"
"${ASSETS}/build.sh" "${ARCH}" >/dev/null

PAUSE=(-S)
[[ "${NO_PAUSE:-0}" == "1" ]] && PAUSE=()

echo "QEMU ${ARCH}: GDB stub on tcp::${PORT}, kernel ${KERNEL}" >&2
exec "${QEMU[@]}" -kernel "${KERNEL}" -display none -monitor none -serial "${SERIAL}" \
  -gdb "tcp::${PORT}" ${PAUSE[@]+"${PAUSE[@]}"} "$@"
