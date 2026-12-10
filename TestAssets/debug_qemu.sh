#!/usr/bin/env bash
# Boots a test kernel in QEMU (paused, GDB stub on PORT) and launches Archer connected
# to it over GDB/MI3 with the kernel's symbols. QEMU stops when Archer quits; the
# kernel's serial output is in TestAssets/build/serial-<arch>.log.
# Usage: TestAssets/debug_qemu.sh <aarch64|x86_64> [app options]
# Environment: PORT (default 1234), GDB (cross gdb to use), plus run.sh's NO_BUILD / CONFIG.
set -euo pipefail

ASSETS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${ASSETS}/.." && pwd)"
ARCH="${1:-}"
[[ $# -gt 0 ]] && shift
export PORT="${PORT:-1234}"

case "${ARCH}" in
  aarch64) CANDIDATES=(aarch64-elf-gdb aarch64-none-elf-gdb aarch64-linux-gnu-gdb gdb-multiarch) ;;
  x86_64)  CANDIDATES=(x86_64-elf-gdb gdb-multiarch gdb) ;;
  *) echo "Usage: $0 <aarch64|x86_64> [app options]" >&2; exit 2 ;;
esac

if [[ -z "${GDB:-}" ]]; then
  for candidate in "${CANDIDATES[@]}"; do
    if command -v "${candidate}" >/dev/null; then GDB="$(command -v "${candidate}")"; break; fi
  done
fi
if [[ -z "${GDB:-}" ]]; then
  echo "Error: no GDB for ${ARCH} found (tried ${CANDIDATES[*]}); install one, e.g. brew install ${CANDIDATES[0]}, or set GDB=" >&2
  exit 1
fi

if lsof -nP -iTCP:"${PORT}" -sTCP:LISTEN >/dev/null 2>&1; then
  echo "Error: port ${PORT} is already in use (another QEMU?); set PORT=" >&2
  exit 1
fi

SERIAL_LOG="${ASSETS}/build/serial-${ARCH}.log"
mkdir -p "${ASSETS}/build"
: > "${SERIAL_LOG}"
SERIAL="file:${SERIAL_LOG}" "${ASSETS}/qemu.sh" "${ARCH}" &
QEMU_PID=$!
trap 'kill "${QEMU_PID}" 2>/dev/null || true' EXIT

# Wait for the stub to listen before Archer connects.
for _ in $(seq 50); do
  lsof -nP -iTCP:"${PORT}" -sTCP:LISTEN >/dev/null 2>&1 && break
  kill -0 "${QEMU_PID}" 2>/dev/null || { echo "Error: QEMU exited" >&2; exit 1; }
  sleep 0.1
done

echo "Serial output: tail -f ${SERIAL_LOG}" >&2
"${REPO_ROOT}/scripts/run_gdb.sh" "${PORT}" \
  --arch "${ARCH}" \
  --gdb-binary-path "${GDB}" \
  --symbol-file-path "${ASSETS}/build/kernel-${ARCH}.elf" \
  --cwd "${ASSETS}" \
  "$@"
