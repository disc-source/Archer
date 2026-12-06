# Feature Checklist: gdb-ui vs. Debugger Research

As of 2026-12-05. Each feature from [`debugger_research.md`](debugger_research.md) is listed here. For each one, the checklist shows whether gdb-ui implements it today and how practical it would be to build on **GDB** or **LLDB**.

**Live backends:** none.

- The GDB/MI and LLDB backends were removed in commit `11b3bb9`.
- Every ticked feature works in the UI, the `DebuggerBackend` protocol and `MockBackend` (the kernel fixtures).
- Against a real target, a ticked feature also needs a backend that implements the matching protocol method.

## Summary

| Area | Done | Partial | Not done |
| --- | ---: | ---: | ---: |
| 1. Target acquisition & sessions | 0 | 3 | 6 |
| 2. Execution control & stepping | 6 | 1 | 7 |
| 3. Breakpoints & watchpoints | 5 | 2 | 5 |
| 4. State inspection views | 21 | 4 | 15 |
| 5. Binary analysis & search | 0 | 0 | 7 |
| 6. Live mutation & patching | 1 | 1 | 4 |
| 7. Concurrency & multi-process | 1 | 0 | 6 |
| 8. Tracing & time travel | 0 | 1 | 4 |
| 9. Profiling & production | 0 | 0 | 3 |
| 10. Extensibility & UX | 4 | 2 | 3 |

The app is strongest in the core inspection views from tier 1 of the research. It also has most of the tier-2 UI work, such as jump arrows, token highlighting, the memory map, flag toggles and inline values. Its gaps are session types other than QEMU/remote, analysis, tracing and scripting.

## Legend

**App status**

| Mark | Meaning |
| --- | --- |
| [x] | Implemented in UI + `DebuggerBackend` protocol + mock |
| [~] | Partially implemented (the note says what is missing) |
| [ ] | Not implemented |

**Feasibility** (GDB and LLDB columns)

| Mark | Meaning |
| --- | --- |
| **Native** | A direct command, MI record or SB API call exists |
| **Script** | Needs the debugger's Python API, or a loop of native commands driven by the frontend |
| **Frontend** | The debugger supplies raw data (memory, disassembly, registers); the logic lives in gdb-ui |
| **External** | Needs another tool (rr, Ghidra, Capstone, Keystone, Unicorn, QEMU monitor) |
| **No** | Not practical with that debugger |

GDB means GDB/MI plus the Remote Serial Protocol (RSP) and the Python API. LLDB means the SB API (or `lldb-dap`), including its `gdb-remote` client for gdbserver and QEMU stubs.

---

## 1. Target Acquisition & Session Management

| Status | Feature | gdb-ui today | GDB | LLDB |
| :---: | --- | --- | --- | --- |
| [ ] | Launch local executable (args, env, cwd) | — | Native: `-file-exec-and-symbols`, `-exec-arguments`, `-environment-cd`, `-exec-run` | Native: `SBTarget.Launch(SBLaunchInfo)` |
| [ ] | Direct DLL / shared-library loading | — | No (Windows/OllyDbg idea) | No |
| [ ] | Attach / detach by PID | — | Native: `-target-attach`, `-target-detach` | Native: `AttachToProcessWithID`, `SBProcess.Detach` |
| [ ] | Wait-for-process / auto-attach | — | Script (poll process list, then attach) | Native: `process attach --name X --waitfor` |
| [ ] | Child process & fork following | — | Native: `follow-fork-mode`, `detach-on-fork`, multi-inferior | Native for one side: `target.process.follow-fork-mode`; no simultaneous parent + child |
| [ ] | Post-mortem / core dump | — | Native: `core-file` / `-target-select core` | Native: `target create --core` |
| [~] | Remote & cross-architecture | Connection sheet, Test Connection, architecture switch (`dynamicArchSwitch`), load symbols with text offset; mock transport only | Native: `target remote` / `extended-remote`, `set architecture` | Native: `gdb-remote`; stubs without `target.xml` need a register definition file |
| [~] | Kernel & hypervisor (QEMU stub) | Kernel fixtures (AArch64, x86_64 paging), QEMU monitor console, physical-memory reads | Native: QEMU gdbstub; `monitor` passes through via `qRcmd` | Native: QEMU gdbstub works; monitor via `process plugin packet monitor` |
| [~] | Session persistence | Connection config and disassembly columns are saved; breakpoints, watches, layout and labels are not | Frontend (GDB `save breakpoints` helps) | Frontend (`breakpoint write` / `read` helps) |

## 2. Execution Control & Stepping

| Status | Feature | gdb-ui today | GDB | LLDB |
| :---: | --- | --- | --- | --- |
| [x] | Continue / pause / stop | Toolbar; Stop kills the target | Native: `-exec-continue`, `-exec-interrupt`, `kill` | Native: `Continue`, `Stop`, `Kill` |
| [~] | Restart | Continue after the target exits reconnects | Native: `-exec-run` again | Native: relaunch |
| [x] | Step over / into (source line) | Toolbar | Native: `-exec-next`, `-exec-step` | Native: `StepOver`, `StepInto` |
| [x] | Step out / finish | Toolbar; return value not shown | Native: `-exec-finish` (reports the return value) | Native: `StepOut`, `GetStopReturnValue` |
| [ ] | Smart Step Into (choose the call) | — | Script (temporary breakpoint at the chosen callee) | Native: `thread step-in -t <func>` |
| [ ] | Just My Code / step filtering | — | Native: `skip file`, `skip function` | Native: `target.process.thread.step-avoid-regexp` |
| [x] | Instruction step into / over | Toolbar granularity and command palette | Native: `-exec-step-instruction`, `-exec-next-instruction` | Native: `StepInstruction(step_over)` |
| [ ] | Execute till return (to `RET`) | — | Script (`stepi` until a return instruction) | Script |
| [ ] | Execute till user code | — | Script (step until PC is in the user module range) | Script |
| [x] | Run to cursor | Disassembly context menu (`runToAddress`) | Native: `-exec-until`, or temporary breakpoint + continue | Native: `thread until`, or one-shot breakpoint |
| [x] | Set next statement (change PC) | Disassembly context menu (`setProgramCounter`, `setNextStatement` capability) | Native: `jump`, `set $pc` | Native: `thread jump`, `register write pc` |
| [ ] | Drop / restart frame | — | Script: `return` + `jump` (side effects are not undone) | Script: `thread return` + `thread jump` |
| [ ] | Animate into / over | — | Frontend (timed step loop) | Frontend |
| [ ] | Reverse / time-travel execution | `reverseExecution` capability flag only; no UI | Native: `record full` / `record btrace`, `-exec-continue --reverse`; with External: rr | Limited: recent LLDB can reverse-continue against a `gdb-remote` replay server such as rr; no built-in recording |

## 3. Breakpoints, Watchpoints & Traps

| Status | Feature | gdb-ui today | GDB | LLDB |
| :---: | --- | --- | --- | --- |
| [x] | Software breakpoint | Gutter click (source and disassembly), Breakpoints panel | Native: `-break-insert` | Native: `BreakpointCreateByLocation` / `ByAddress` |
| [x] | Hardware execution breakpoint | Default when the backend reports `hardwareBreakpoints` | Native: `-break-insert -h` / `hbreak` | Native on supported targets: `breakpoint set -H` |
| [x] | Data watchpoint (read / write / access) | Breakpoints panel add form | Native: `-break-watch` (`-r`, `-a`) | Native: `watchpoint set … -w read/write/read_write` |
| [ ] | Memory / page breakpoint | — | No (with QEMU: External, page-table tricks) | No |
| [x] | Conditional breakpoint | Breakpoints panel | Native: `-break-condition` | Native: `SBBreakpoint.SetCondition` |
| [~] | Hit count / ignore count | Hit count is shown; ignore count can't be set | Native: `-break-after`; "every Nth" needs a Script | Native: `SetIgnoreCount`; "every Nth" needs a Script |
| [x] | Logpoint / tracepoint | Logpoint kind with a message | Native: `dprintf` | Native: breakpoint commands + auto-continue |
| [ ] | Dependent / chained breakpoint | — | Script (breakpoint `commands` enable another) | Script (breakpoint callback) |
| [~] | One-shot / temporary | Used internally by run-to-address; not offered to the user | Native: `tbreak`, `-break-insert -t` | Native: `-o` / `SetOneShot` |
| [ ] | Catchpoints (load, syscall, exception, signal, fork) | — | Native: `catch load/syscall/throw/signal/fork` | Partial: exception breakpoints, `process handle`, stop on shared-library events; no syscall catch |
| [ ] | Regex / wildcard breakpoint | — | Native: `rbreak` | Native: `breakpoint set -r` |
| [ ] | Pending / deferred breakpoint | — | Native: `-break-insert -f` | Native (breakpoints always resolve lazily) |

## 4. State Inspection Views

### A. Code & Disassembly

| Status | Feature | gdb-ui today | GDB | LLDB |
| :---: | --- | --- | --- | --- |
| [x] | Source view: syntax highlighting, PC marker, breakpoint gutter | AppKit canvas, tabs, file browser, search roots | Native: `-file-list-exec-source-files`, frame location | Native: `SBLineEntry`, compile units |
| [x] | Inline variable values | Ghost annotations from the locals snapshot | Frontend | Frontend |
| [x] | Hover DataTips (value, `&expr`, `*expr`) | Hover bubble with address and dereferenced value | Native: `-data-evaluate-expression` | Native: `EvaluateExpression` |
| [ ] | Pinned DataTips | — | Frontend | Frontend |
| [x] | Disassembly with opcodes and configurable syntax | Intel / AT&T, column chooser, related functions | Native: `-data-disassemble`, `set disassembly-flavor` | Native: `ReadInstructions`, `disassemble -F intel/att` |
| [x] | Jump / branch arrows with taken / not taken | `BranchAnalyzer` evaluates flags | Frontend | Frontend |
| [x] | Instruction token highlighting | Click a token to highlight every occurrence | Frontend | Frontend |
| [x] | Mixed source + assembly | Mode toggle | Native: `-data-disassemble` modes 4/5 | Native: `disassemble --mixed` |
| [ ] | Decompiler view | — | External (Ghidra headless, Rizin) | External |
| [ ] | Control-flow graph | — | Frontend (from disassembly) | Frontend |
| [x] | Integrated instruction reference | `InstructionDocumentationProvider` | Frontend | Frontend |
| [x] | Symbol table browser | Symbols drawer (`symbolTable`): functions and variables, name / `0x` address search, jump to Disassembly, Hex, Source, breakpoint | Native: `maint print msymbols` + `-symbol-info-functions/-variables` | Native: `image dump symtab` (main executable) |

### B. Registers & Flags

| Status | Feature | gdb-ui today | GDB | LLDB |
| :---: | --- | --- | --- | --- |
| [x] | Grouped register bank | General, Flags, System/Control, FP/SIMD, Segments | Native: `-data-list-register-names/values`, `target.xml` groups | Native: `SBFrame.GetRegisters` (register sets) |
| [~] | SIMD lanes as float / int vectors | FP/SIMD group shown as raw hex | Native: unions such as `v4_float` | Native: `register read -f` vector formats |
| [x] | Change highlighting | `DiffEngine` | Native: `-data-list-changed-registers` (or Frontend) | Frontend |
| [~] | Pointer telescoping | Register annotation field; no multi-level chain | Frontend (memory reads + `info symbol`) | Frontend (memory reads + `image lookup -a`) |
| [x] | Individual flag toggles | Click a flag bit (`toggleFlag`) | Native: `set $eflags`, `-data-write-register-values` | Native: `register write` |

### C. Memory, Hex & Stack

| Status | Feature | gdb-ui today | GDB | LLDB |
| :---: | --- | --- | --- | --- |
| [x] | Hex + ASCII dump | Virtualized hex grid, 256-byte window | Native: `-data-read-memory-bytes` | Native: `SBProcess.ReadMemory` |
| [~] | Multi-format view (ints, floats, UTF-16) | Value inspector shows one 64-bit little-endian value | Frontend | Frontend |
| [x] | Lock dump to an expression (e.g. `$sp`) | Hex pane lock field | Native: expression evaluation | Native |
| [ ] | Multiple independent dump tabs | One hex pane | Frontend | Frontend |
| [x] | Memory diff highlighting | Changed bytes highlighted | Frontend | Frontend |
| [x] | Virtual / physical memory space | Space picker (`physicalMemoryRead`) | External: QEMU `monitor xp` | External: QEMU monitor via packet |
| [x] | Dynamic stack view at SP | Stack drawer: slots, offsets, follow address | Frontend | Frontend |
| [ ] | Stack return-address / canary annotations | — | Frontend (+ `info symbol`) | Frontend (+ `image lookup`) |
| [x] | Memory map | Memory Map drawer with permissions and names | Native: `info proc mappings` (native / gdbserver); with QEMU: External, `monitor info mem` | Native: `GetMemoryRegions` (needs `qMemoryRegionInfo`; QEMU lacks it) |
| [ ] | Heap inspector | — | Script (pwndbg / GEF approach) | Script |
| [~] | Struct / type overlay on memory | Only by typing a cast as a watch expression | Native: `p *(T*)addr` | Native: `expr *(T*)addr` |

### D. Variables, Watches & Visualizers

| Status | Feature | gdb-ui today | GDB | LLDB |
| :---: | --- | --- | --- | --- |
| [x] | Locals with change highlighting | Locals panel, expandable tree | Native: `-stack-list-variables`, `-var-create` | Native: `SBFrame.GetVariables` |
| [ ] | Autos (variables near the current line) | — | Frontend | Frontend |
| [x] | Watch expressions | Add, remove, expand; refreshed on every stop | Native: `-var-create`, `-var-update` | Native: `EvaluateExpression`, `SBValue` |
| [ ] | Format specifiers and array slicing | — | Native: `-var-set-format`, `*p@10` | Native: `-f x`, `parray 10 p` |
| [ ] | Pretty printers / synthetic children | Depends on the backend | Native: Python pretty-printers (`-enable-pretty-printing`) | Native: type summaries / synthetic children |
| [ ] | Graphical visualizers (bitmap, plot, table) | — | Frontend | Frontend |
| [ ] | Object IDs / tracked instances | — | Partial: value history `$N`, convenience variables | Partial: `$N` result variables |

### E. Call Stack & OS Internals

| Status | Feature | gdb-ui today | GDB | LLDB |
| :---: | --- | --- | --- | --- |
| [x] | Call stack with frame selection | Call Stack & Cores panel; selecting a frame refreshes locals and registers | Native: `-stack-list-frames`, `-stack-select-frame` | Native: `SBThread.GetFrameAtIndex` |
| [ ] | Inlined frames / tail calls marked | — | Native (inline frames in MI) | Native (`IsInlined`) |
| [ ] | Modules / loaded libraries | — | Native: `-file-list-shared-libraries` | Native: `image list` / `SBTarget.GetModuleAtIndex` |
| [ ] | Security mitigations (checksec) | — | Frontend (parse ELF) | Frontend (parse ELF / Mach-O) |
| [ ] | OS objects (fds, sockets, GOT/PLT) | — | Partial: `info proc`, `info files` (Linux native) | Partial |

## 5. Binary Analysis, Reverse Engineering & Search

| Status | Feature | gdb-ui today | GDB | LLDB |
| :---: | --- | --- | --- | --- |
| [ ] | Static + dynamic code analysis | — | Frontend / External (Capstone) | Frontend / External |
| [ ] | Cross-references | — | Frontend / External | Frontend / External |
| [ ] | Byte / masked pattern search | — | Native exact search: `find`; masks need Frontend | Native exact search: `memory find`; masks need Frontend |
| [ ] | Library signature recognition | — | External | External |
| [ ] | Memory dump / unpacking | — | Native: `dump memory` (no import rebuild) | Native: `memory read --outfile` |
| [ ] | Labels, comments, bookmarks | Navigation back / forward history exists | Frontend | Frontend |
| [ ] | Emulation / ROP gadgets | — | External (Unicorn) | External |

## 6. Live Mutation, Patching & Hot Reload

| Status | Feature | gdb-ui today | GDB | LLDB |
| :---: | --- | --- | --- | --- |
| [x] | Register and memory editing | Register writes, flag toggles, hex Patch Memory popover | Native: `-data-write-register-values`, `-data-write-memory-bytes` | Native: `register write`, `SBProcess.WriteMemory` |
| [ ] | Inline assembler | — | External (Keystone) + memory write | External (Keystone) + memory write |
| [ ] | Patch manager / export patched binary | — | Frontend | Frontend |
| [~] | Function call injection | Only by typing `call …` in the console | Native: `call f(x)` | Native: `expr f(x)` |
| [ ] | Edit and Continue / hot reload | — | Partial: `compile code` injects code | No |
| [ ] | Anti-anti-debugging | — | Script | Script |

## 7. Concurrency, Multi-Thread & Multi-Process

| Status | Feature | gdb-ui today | GDB | LLDB |
| :---: | --- | --- | --- | --- |
| [x] | Thread / vCPU list and switching | Call Stack & Cores panel | Native: `-thread-info`, `-thread-select` | Native: `SBProcess.GetThreadAtIndex`, `SetSelectedThread` |
| [ ] | Freeze / thaw threads | — | Partial: non-stop mode, `-exec-continue --thread` | Native: `SBThread.Suspend` / `Resume` |
| [ ] | Scheduler locking | — | Native: `set scheduler-locking step` | Native: `--run-mode this-thread` |
| [ ] | Parallel stacks | — | Frontend (from `thread apply all bt`) | Frontend (backtrace of every thread) |
| [ ] | Parallel watch | — | Frontend (evaluate per thread) | Frontend |
| [ ] | Async / coroutine stacks | — | Script (per language) | Partial: Swift async built in; others need a Script |
| [ ] | Multi-process session | — | Native: inferiors (`add-inferior`) | Partial: one process per target, several targets |

## 8. Tracing, Recording & Time Travel

| Status | Feature | gdb-ui today | GDB | LLDB |
| :---: | --- | --- | --- | --- |
| [ ] | Run trace / instruction trace | — | Native: `record` + `record instruction-history` | Native on Linux: Intel PT plugin (`thread trace start`) |
| [ ] | Coverage highlighting | — | Frontend over trace data | Frontend over trace data |
| [ ] | Hardware branch trace (Intel PT / LBR) | — | Native: `record btrace pt` (Linux) | Native: `trace` intel-pt (Linux) |
| [ ] | Record & replay / TTD | — | External: rr (`rr replay` server) works over MI | Limited (see §2 reverse execution) |
| [~] | Checkpoints / snapshots | Only by typing `savevm` / `loadvm` in the QEMU monitor console | Native: `checkpoint` (Linux native); with QEMU: External, `savevm` / `loadvm` | No native support; with QEMU: External, same monitor commands |

## 9. Profiling, Diagnostics & Production

| Status | Feature | gdb-ui today | GDB | LLDB |
| :---: | --- | --- | --- | --- |
| [ ] | Inline PerfTips (step timing) | — | Frontend | Frontend |
| [ ] | CPU / memory diagnostics timeline | — | External | External (Instruments on macOS) |
| [ ] | Snapshot / production debugging | — | No | No |

## 10. Extensibility, Automation & UX

| Status | Feature | gdb-ui today | GDB | LLDB |
| :---: | --- | --- | --- | --- |
| [x] | Command console | Debugger console + QEMU monitor; output batched off the main thread, 2000-line cap | Native: `-interpreter-exec console` | Native: `SBCommandInterpreter.HandleCommand` |
| [ ] | Tab completion and history in the console | — | Native: `-complete` | Native: `HandleCompletion` |
| [ ] | Embedded scripting | — | Native: Python API | Native: Python API |
| [~] | Plugin architecture | `BackendRegistry` for backend plugins; no UI plugins | — | — |
| [~] | Standard debug protocol | Own `DebuggerBackend` abstraction; no DAP | Native: GDB/MI; DAP via `gdb -i=dap` (GDB 14+) | Native: SB API; DAP via `lldb-dap` |
| [x] | Fuzzy command palette | ⌘K: actions, jump to address, inspect hex | Frontend | Frontend |
| [x] | Saved perspectives / layouts | Source, Hybrid and Low-Level perspectives (⌘1–3) | Frontend | Frontend |
| [x] | Navigation history | Back / forward | Frontend | Frontend |
| [ ] | AI-assisted debugging | — | Frontend + an LLM | Frontend + an LLM |

---

## Protocol Notes

**GDB (MI + RSP + Python).**

- The broadest fit for gdb-ui's QEMU/kernel focus. QEMU's gdbstub, `monitor` pass-through, `set architecture` and `add-symbol-file -o` all map directly onto existing capabilities.
- MI gives structured results for execution, breakpoints, varobjs, registers, disassembly and memory.
- It is the only one of the two with built-in recording, `rr` integration, catchpoints for syscalls and fork, and multi-inferior sessions.
- **Weak spots:**
  - no memory map from bare QEMU stubs
  - MI output is weakly typed (tuples and lists that need care)
  - pretty-printers need `-enable-pretty-printing`

**LLDB (SB API / lldb-dap / gdb-remote).**

- **Strengths:**
  - a richer typed API (`SBValue`, data formatters)
  - lazy breakpoints by default
  - `--waitfor` attach
  - thread suspend
  - strong macOS / Mach-O support
- **Weak spots for this app:**
  - QEMU stubs often need a register definition file
  - no `qMemoryRegionInfo` from QEMU, so the memory map must come from the QEMU monitor
  - weaker hardware-breakpoint support on some targets
  - no syscall catchpoints
  - limited reverse execution
- **Integration options:**
  - The SB API is C++ with Python bindings, so gdb-ui would need a C++ bridge or a Python helper process.
  - `lldb-dap` speaks DAP over JSON, which avoids that, but DAP lacks raw register and memory-map detail.

**Both:**

- Everything marked Frontend works against either debugger once the backend supplies memory, registers and disassembly. That covers telescoping, CFG, parallel stacks, patch tracking, multi-format hex and checksec.
- The `DebuggerBackend` protocol is the right seam: one GDB/MI backend and one LLDB backend can share all of it.

## Suggested Next Steps

1. **Restore a live GDB/MI backend.** Every checked item above is mock-only until one exists.
   - Start with `target remote` to QEMU, since that matches the existing fixtures and capabilities.
2. **Cheap backend-native wins (Native on both):**
   - temporary breakpoints
   - ignore counts
   - regex breakpoints
   - Just My Code skip rules
   - catchpoints (GDB)
   - modules list
   - console tab completion
3. **Frontend wins on existing data:**
   - multi-format value inspector
   - multiple hex tabs
   - pointer telescoping chains
   - stack return-address annotations
   - persisting breakpoints and watches in the session
4. **Larger differentiators:**
   - CFG view
   - parallel stacks
   - patch manager
   - rr-backed reverse execution through GDB
