# Test Assets

Real programs and kernels for testing Archer against live debuggers, as opposed to the
`--mock` fixtures: LLDB debugging native macOS programs, and GDB/MI3 attached to QEMU's
GDB stub. Everything is built with debug info and without optimization into
`TestAssets/build/`, which git ignores.

## Quick start

```bash
TestAssets/debug_lldb.sh c          # or cpp, rust, swift
TestAssets/debug_qemu.sh x86_64     # or aarch64
```

Each script builds its target and then launches Archer (through `scripts/run_lldb.sh` or
`scripts/run_gdb.sh`), so options for the app go at the end:

```bash
TestAssets/debug_lldb.sh c --executable-args "one two" --run-to checksum
TestAssets/debug_qemu.sh x86_64 --log-traffic --syntax att
NO_BUILD=1 TestAssets/debug_lldb.sh rust      # skip rebuilding Archer
```

## What's here

| Path | Target | What it exercises |
| --- | --- | --- |
| `lldb/showcase.c` | `build/showcase-c` | structs, a union, a linked list, recursion (`fib`), a loop (`checksum`), a 0x00–0xff heap buffer for the hex view, 3 pthreads, stdout and stderr |
| `lldb/showcase.cpp` | `build/showcase-cpp` | virtual classes, a template `Matrix`, `vector`/`map`/`optional`/`unique_ptr`, a lambda, a thrown and caught exception, `std::thread` |
| `lldb/showcase.rs` | `build/showcase-rust` | enums with data, trait objects, `Vec`/`HashMap`/`Result`, recursion (`depth`), 3 threads |
| `lldb/showcase.swift` | `build/showcase-swift` | classes, generic struct, enums with associated values, optionals, closures, a detached thread |
| `qemu/common/kernel.c` | `build/kernel-<arch>.elf` | a freestanding kernel that runs a task scheduler forever: globals in `.data`/`.bss` (`ticks`, `tasks`, `pattern`), recursion (`factorial`), serial output |
| `qemu/aarch64/` | `build/kernel-aarch64.elf` | boot code for QEMU `virt` (EL1, PL011 UART) |
| `qemu/x86_64/` | `build/kernel-x86_64.elf` | PVH boot code: 32-bit entry, page tables, switch to long mode (COM1 serial) |

The kernel never exits, so Pause always lands in live code. Good breakpoints:
`kernel_main`, `schedule`, `task_tick`, `checksum`. On x86_64, stopping at reset shows
the CPU in real mode at `0xfff0`, before the PVH boot code runs.

## Scripts

| Script | What it does |
| --- | --- |
| `build.sh [all\|lldb\|qemu\|c\|cpp\|rust\|swift\|aarch64\|x86_64]...` | Build targets (default `all`); skips, with a note, any whose toolchain is missing |
| `debug_lldb.sh <c\|cpp\|rust\|swift> [app options]` | Build the program and debug it in Archer under LLDB |
| `debug_qemu.sh <aarch64\|x86_64> [app options]` | Boot the kernel in QEMU paused, then connect Archer over GDB/MI3 with its symbols. QEMU stops when Archer quits; serial output goes to `build/serial-<arch>.log` |
| `qemu.sh <aarch64\|x86_64> [qemu args]` | Only boot the kernel, paused, with the GDB stub, serial on this terminal (`Ctrl-C` quits). Connect from Archer's connection screen, or `scripts/run_gdb.sh 1234 --symbol-file-path TestAssets/build/kernel-x86_64.elf --arch x86_64` |

Environment: `PORT` (GDB stub port, default 1234), `GDB` (cross GDB to use) for
`debug_qemu.sh`; `NO_PAUSE=1` and `SERIAL` for `qemu.sh`; `NO_BUILD` and `CONFIG` as in
`scripts/run.sh`.

## Requirements

- Xcode Command Line Tools: `clang`, `swiftc`, `lldb-dap`.
- Rust via [rustup](https://rustup.rs) for the Rust program. Its `rust-lld` also links
  the kernels; `ld.lld` (`brew install lld`) works instead.
- `brew install qemu` for the kernels, plus a GDB that knows the architecture:
  `brew install x86_64-elf-gdb` and `brew install aarch64-elf-gdb` (or `gdb-multiarch`).
