#!/usr/bin/env bash
# Builds the test targets into TestAssets/build (git-ignored), with debug info and no
# optimization. Skips, with a note, any target whose toolchain is missing.
# Usage: TestAssets/build.sh [all|lldb|qemu|c|cpp|rust|swift|aarch64|x86_64]...
set -euo pipefail

ASSETS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="${ASSETS}/build"
mkdir -p "${OUT}"

note() { printf '%s\n' "$*" >&2; }
have() { command -v "$1" >/dev/null 2>&1; }

build_c() {
  clang -g -O0 -Wall -o "${OUT}/showcase-c" "${ASSETS}/lldb/showcase.c"
}

build_cpp() {
  clang++ -g -O0 -Wall -std=c++17 -o "${OUT}/showcase-cpp" "${ASSETS}/lldb/showcase.cpp"
}

build_rust() {
  if ! have rustc; then note "skip rust: rustc not found (https://rustup.rs)"; return; fi
  rustc -g -C opt-level=0 --edition 2021 -o "${OUT}/showcase-rust" "${ASSETS}/lldb/showcase.rs"
}

build_swift() {
  swiftc -g -Onone -o "${OUT}/showcase-swift" "${ASSETS}/lldb/showcase.swift"
}

# Freestanding ELF kernels: clang compiles, rust-lld (shipped with rustup) or ld.lld links.
find_lld() {
  if have ld.lld; then echo "ld.lld"; return; fi
  local lld
  lld="$(find "${HOME}/.rustup/toolchains" -name rust-lld -path '*/bin/rust-lld' 2>/dev/null | head -n 1 || true)"
  if [[ -n "${lld}" ]]; then echo "${lld} -flavor gnu"; fi
}

build_kernel() {
  local arch="$1" target cflags
  local lld
  lld="$(find_lld)"
  if [[ -z "${lld}" ]]; then
    note "skip ${arch} kernel: no ELF linker (brew install lld, or install Rust via rustup for rust-lld)"
    return
  fi
  case "${arch}" in
    aarch64) target=aarch64-none-elf; cflags=(-mgeneral-regs-only) ;;
    x86_64)  target=x86_64-none-elf;  cflags=(-mno-red-zone -mcmodel=kernel -fno-pic -mno-sse) ;;
  esac
  local dir="${ASSETS}/qemu/${arch}" obj="${OUT}/obj-${arch}"
  mkdir -p "${obj}"
  local common=(--target="${target}" -g -O0 -ffreestanding -fno-stack-protector -fno-builtin -nostdlib -Wall "${cflags[@]}")
  clang "${common[@]}" -c "${dir}/boot.S" -o "${obj}/boot.o"
  clang "${common[@]}" -c "${dir}/arch.c" -o "${obj}/arch.o"
  clang "${common[@]}" -DARCH_NAME="\"${arch}\"" -c "${ASSETS}/qemu/common/kernel.c" -o "${obj}/kernel.o"
  # shellcheck disable=SC2086 # lld may carry "-flavor gnu"
  ${lld} -nostdlib -static -T "${dir}/linker.ld" -o "${OUT}/kernel-${arch}.elf" "${obj}/boot.o" "${obj}/arch.o" "${obj}/kernel.o"
}

TARGETS=("$@")
[[ ${#TARGETS[@]} -eq 0 ]] && TARGETS=(all)

for target in "${TARGETS[@]}"; do
  case "${target}" in
    all)     build_c; build_cpp; build_rust; build_swift; build_kernel aarch64; build_kernel x86_64 ;;
    lldb)    build_c; build_cpp; build_rust; build_swift ;;
    qemu)    build_kernel aarch64; build_kernel x86_64 ;;
    c)       build_c ;;
    cpp)     build_cpp ;;
    rust)    build_rust ;;
    swift)   build_swift ;;
    aarch64|x86_64) build_kernel "${target}" ;;
    *) note "unknown target: ${target}"; exit 2 ;;
  esac
done

ls -1 "${OUT}" | grep -v '^obj-' | sed "s|^|${OUT}/|"
