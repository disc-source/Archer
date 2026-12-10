# Archer

> **Disclaimer:** This app is 100% vibecoded. Expect rough edges, experimental code, and rapid AI-assisted iteration.

A native **macOS 14+** graphical debugger frontend built with **SwiftUI + AppKit**, designed with a **source-first** workflow that drops effortlessly into an **OllyDbg/x64dbg-style disassembly, register, and memory workspace**.

![Archer debugging a Rust program under LLDB in the Hybrid perspective: source, mixed disassembly with flow arrows, registers, locals and a hex dump](screenshot.png)

Built around a **pluggable `DebuggerBackend` architecture**:
- **`BackendGDBMI3`** — Remote & cross-target GDB over **GDB/MI3** (tuned for **QEMU / OSDev / Kernel** `aarch64` & `x86_64` ELF stubs, `gdbserver`, OpenOCD, and SSH GDB).
- **`BackendLLDB`** — Native macOS debugging of Mach-O `arm64` & `x86_64` executables through LLDB (via `lldb-dap`).
- **`BackendMock`** — Built-in AArch64 & x86_64 kernel trace fixtures for instant UI ergonomics testing without launching QEMU. Only loaded when the app is started with `--mock` (e.g. `swift run Archer --mock`).

New backends (e.g. other DAP adapters or `rr`) plug in behind the same protocol without touching the UI.

## Quick Start (macOS 14+ / Xcode 15.3+)

```bash
# Open modular workspace directly in Xcode:
open Package.swift

# Or build & launch from Terminal:
swift run Archer

# Run headless unit tests (no Xcode needed: uses the local XCTest runner in Tests/XCTest):
scripts/test.sh              # all suites
scripts/test.sh Registers    # only tests whose Class.method contains "Registers"
swift run DebuggerUITests    # a single suite
```

## Connecting to QEMU (AArch64 / x86_64 OSDev)

1. Start QEMU paused with its GDB stub:
   ```bash
   qemu-system-aarch64 -M virt -cpu cortex-a72 -kernel kernel.elf -nographic -s -S
   ```
2. In `Archer`, on the connection screen pick **GDB/MI3 Remote**, select your cross-GDB binary (e.g. `aarch64-elf-gdb`, `x86_64-elf-gdb`, or `gdb`), set `localhost:1234`, attach your `kernel.elf`, and connect.
3. Switch perspectives anytime:
   - `Cmd+1` — **Source-First**
   - `Cmd+2` — **Hybrid Source + Disassembly** (synced line ↔ instruction + jump arrows)
   - `Cmd+3` — **Low-Level / Reverse Engineering** (4-pane Disasm, Registers, Hex, Stack)

## Launch Scripts

All scripts build the app first (set `NO_BUILD=1` to skip, `CONFIG=release` for a release build) and pass extra arguments through to the app. Run `scripts/run.sh --help` to list every launch option.

| Script | What it does |
| --- | --- |
| `scripts/run.sh` | Build and launch Archer |
| `scripts/run_gdb.sh [[host:]port]` | Connect to a GDB remote stub (QEMU `-s`, `gdbserver`, OpenOCD) over TCP |
| `scripts/run_lldb.sh <program>` | Debug a local macOS executable under LLDB (`lldb-dap`) |
| `scripts/run_mock.sh [arm\|x86\|<fixture-id>]` | Launch against the built-in mock backend |
| `scripts/run_logged.sh` | Launch with backend wire-traffic logging (`--log-traffic`) |
| `scripts/run_no_mock.sh` | Launch with only the real backends (drops `--mock`) |
| `scripts/test.sh [filter]` | Run the unit test suites |
| `scripts/package_app.sh [version]` | Build a release `dist/Archer.app` bundle |

Examples:

```bash
scripts/run_gdb.sh 1234 --symbol-file-path build/kernel.elf --arch x86_64
scripts/run_lldb.sh .build/debug/hello --executable-args "a b" --no-stop-on-entry
scripts/run_mock.sh x86 --syntax att
```

To test against live debuggers rather than the mock backend, `TestAssets/` holds small C, C++, Rust and Swift programs for LLDB and freestanding aarch64/x86_64 kernels for QEMU, with scripts that build them and launch Archer connected: `TestAssets/debug_lldb.sh rust`, `TestAssets/debug_qemu.sh x86_64`. See [TestAssets/README.md](TestAssets/README.md).

## Logging

Archer logs to macOS unified logging under the subsystem `dev.sahayaraj.archer`, with the categories `gdb`, `lldb`, `wire` (every message sent to or received from gdb / lldb-dap) and `session` (Archer's own messages: connection and fetch failures, failed actions, symbols loaded). Archer's own messages appear only here, never in the app's tabs. By default only `notice` and `error` messages are kept: session lifecycle, degraded behavior and failures. `info` (debugger stderr) and `debug` (tolerated failures, wire traffic) cost almost nothing until turned on.

```bash
# Watch everything, debug included (Console.app works too; the full path dodges zsh's own `log` builtin):
/usr/bin/log stream --level debug --predicate 'subsystem == "dev.sahayaraj.archer"'

# Choose what is kept (needs sudo; add --category gdb|lldb|wire|session for one channel):
sudo /usr/bin/log config --subsystem dev.sahayaraj.archer --mode level:debug   # or level:info
sudo /usr/bin/log config --subsystem dev.sahayaraj.archer --mode level:off     # disable
sudo /usr/bin/log config --subsystem dev.sahayaraj.archer --reset              # back to defaults
```

`--log-traffic` (or `scripts/run_logged.sh`) is separate: it shows the wire traffic, pretty-printed, in a Wire Log tab next to the Console (the tab appears only with this flag). Nothing is printed to the terminal Archer was launched from. The Console tab shows only the debugged program's output; commands to the debugger, its replies, and its own log and stderr are in the tab named after it (GDB or LLDB).

## Project Layout

| Module | Role |
| --- | --- |
| `Sources/DebuggerCore` | Backend protocol, immutable models, diff engine, branch analyzer: no UI and no GDB specifics |
| `Sources/DebuggerUI` | SwiftUI shell plus AppKit (CoreText/CoreGraphics) high-density panes |
| `Sources/BackendGDBMI3` | GDB/MI3 driver for QEMU, OSDev, embedded and remote/cross GDB targets |
| `Sources/BackendLLDB` | LLDB driver over the Debug Adapter Protocol (`lldb-dap`) |
| `Sources/BackendMock` | Deterministic mock backend with kernel fixtures |
| `Sources/Archer` | App executable that wires the UI to the backends |
| `Tests/` | Per-module test suites plus a lightweight local XCTest stand-in, since the Command Line Tools ship without XCTest |
