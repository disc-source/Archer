# Comprehensive Research: Anatomy & Feature Taxonomy of Debuggers

From classic binary/assembly-level debuggers (**OllyDbg**, **x64dbg**, **WinDbg**) and UNIX workhorses (**GDB**, **LLDB**, **pwndbg/GEF**) to modern graphical & IDE debuggers (**Visual Studio**, **JetBrains**, **VS Code**, **RAD Debugger**, **Chrome DevTools**) and next-generation **Time-Travel / Omniscient** debuggers (**`rr`**, **Pernosco**, **WinDbg TTD**, **Undo/UDB**, **Replay.io**), debuggers share a deep core of capabilities while specializing heavily in UI ergonomics, analysis, and execution control.

---

## High-Level Architecture of a Full-Featured Debugger

```mermaid
flowchart TB
    Target["Target Process / Binary / Core Dump / Remote Stub"]
    Engine["Debug Engine & Control Layer\n(ptrace / Win32 Debug API / GDB-MI / DAP / JTAG)"]
    
    subgraph Core ["Core Capabilities"]
        Exec["Execution Control\n& Stepping"]
        BP["Breakpoints &\nWatchpoints"]
        State["State Inspection\n(CPU, Stack, Mem, Vars)"]
        Mutate["Live Mutation,\nPatching & Hot Reload"]
    end

    subgraph Advanced ["Analysis & Modern Capabilities"]
        Static["Disassembly, CFG,\nDecompilation & XRefs"]
        Trace["Tracing, Profiling &\nTime-Travel Replay"]
        Concur["Concurrency, Threads,\nAsync & Multi-Process"]
        Ext["Scripting, Plugins,\nVisualizers & AI"]
    end

    UI["User Interface / Views\n(CPU Pane, Source, Hex, Graph, Parallel Stacks, Timeline)"]

    Target <--> Engine
    Engine <--> Core
    Engine <--> Advanced
    Core <--> UI
    Advanced <--> UI
```

---

## 1. Target Acquisition & Session Management

How a debugger connects to, launches, or replays code:

* **Launch Local Executable**: Start with custom CLI arguments, environment variables, working directory, stdin/stdout redirection, and elevated/custom user privileges.
* **Direct DLL / Shared Library Loading**: Load and invoke a specific exported function inside a `.dll` or `.so` directly using a loader harness (signature feature of **OllyDbg** and **x64dbg**).
* **Attach / Detach to Running Process**: Live attach by PID or process name, with non-invasive (read-only suspend/inspect) vs. invasive attach, and clean detach without killing the target.
* **Wait-for-Process / Auto-Attach**: Monitor OS process creation (e.g., `IFEO` on Windows or `fork`/`exec` traps on Linux) and automatically attach the instant a matching executable spawns.
* **Child Process & Fork Following**: Follow parent, follow child, or debug both simultaneously (`follow-fork-mode`, `detach-on-fork` in GDB; multi-process debugging in Visual Studio, RAD Debugger, and WinDbg).
* **Post-Mortem / Crash Dump Analysis**: Open ELF core dumps (`.core`), Windows Minidumps (`.dmp`), or kernel crash dumps offline to inspect crashed state without a live CPU.
* **Remote & Cross-Architecture Debugging**: Connect over TCP/serial/SSH to `gdbserver`, `lldb-server`, QEMU stubs, Android ADB, or embedded hardware probes (JTAG/SWD via OpenOCD/J-Link).
* **Kernel & Hypervisor Debugging**: Ring-0 debugging via KD/WinDbg, KGDB, VMware/QEMU GDB stubs, or VM introspection.
* **Session Persistence & Databases**: Save breakpoints, watch expressions, user comments, renamed labels, patches, and window layouts into a workspace database (`.udd` in OllyDbg, `.dd64` JSON in x64dbg, `.idb` in IDA, `.raddbg` in RAD Debugger).

---

## 2. Execution Control & Stepping

* **Basic Flow**: Run/Continue, Pause/Break All, Restart, Stop/Kill.
* **Source-Level Stepping**:
  * *Step Over* (next source line, skipping function bodies)
  * *Step Into* (enter called functions; modern IDEs like Visual Studio/JetBrains offer **Smart Step Into** to pick *which* nested call on a line to enter, e.g., `foo(bar(), baz())`)
  * *Step Out / Finish* (execute until current function returns, displaying the return value)
  * *Just My Code / Step Filtering* (automatically skip stepping into standard library, compiler runtime, or third-party framework internals)
* **Instruction-Level Stepping**:
  * *Step Into Instruction* (`si` / F7) and *Step Over Instruction* (`ni` / F8)
  * *Execute Till Return* (Ctrl+F9 in OllyDbg/x64dbg — runs until `RET` without knowing frame info)
  * *Execute Till User Code* (Alt+F9 in OllyDbg/x64dbg — runs until RIP/EIP leaves system/DLL modules and re-enters user module space, vital for unpacking & reversing)
* **Run to Cursor / Run to Selection**: Temporary one-shot breakpoint at the highlighted line or address.
* **Set Next Statement (Change IP / Jump to Line)**: Move `RIP`/`EIP` backward or forward to skip buggy code or re-execute a block without restarting.
* **Drop Frame / Restart Frame**: Unwind the current stack frame and re-enter the function from the top (supported in JVM/IntelliJ, Chrome DevTools, and some managed runtimes).
* **Animate Into / Animate Over**: Auto-step continuously at a visible cadence while refreshing registers and disassembly (classic **OllyDbg** / **x64dbg** feature for visually watching loops and state changes).
* **Reverse / Time-Travel Execution**: Reverse-continue, reverse-step-over, reverse-step-into, reverse-finish, and scrubbing along an execution timeline (`rr`, WinDbg TTD, GDB `record`, Pernosco, Replay.io).

---

## 3. Breakpoints, Watchpoints & Traps

| Breakpoint Type | Mechanism | Common Uses & Notable Implementations |
| :--- | :--- | :--- |
| **Software Breakpoint** | Patches target byte with trap instruction (`0xCC` / `INT3` on x86, `BRK` on ARM64) | Unlimited count; standard code breakpoints everywhere. |
| **Hardware Execution BP** | CPU debug registers (`DR0`–`DR3` on x86) | Limited (typically 4 on x86); works in ROM/Flash, self-modifying/packed code, and bypasses CRC/integrity checks. |
| **Data / Hardware Watchpoint** | CPU debug registers trapping on memory Read, Write, or Read/Write (1/2/4/8 bytes) | Catching memory corruption, finding *what* mutates a variable or struct field. |
| **Memory / Page Breakpoint** | Marks virtual memory pages `PAGE_GUARD` or `PAGE_NOACCESS` (`mprotect`) | Watching large regions (e.g., an entire heap buffer or `.text` section) for read/write/execute — signature feature of **OllyDbg** & **x64dbg** for finding OEP (Original Entry Point). |
| **Conditional Breakpoint** | Evaluates an expression (e.g., `rax == 0x10 && i > 50` or string comparison) before pausing | Filtering hot loops; OllyDbg/x64dbg evaluate expressions on registers & dereferenced memory. |
| **Hit-Count / Pass-Count BP** | Breaks on the $N$-th hit, every $N$-th hit, or when hit count $\ge N$ | Stopping right before a loop crashes on iteration 1,420. |
| **Logpoint / Tracepoint** | Logs a formatted message/expression without halting execution (or pauses only conditionally) | Non-intrusive printf-debugging without recompiling (OllyDbg "Conditional Log BP", VS Code Logpoints, Visual Studio Tracepoints). |
| **Dependent / Chained BP** | Breakpoint B stays disabled until Breakpoint A is hit | Isolating a shared utility function *only* when called after a specific setup path (Visual Studio, JetBrains). |
| **One-Shot / Temporary BP** | Automatically deletes itself after firing once | `tbreak` in GDB, Run-to-Cursor. |
| **Catchpoints / Event BPs** | Traps OS/runtime events instead of addresses | Break on **DLL/shared-library load/unload**, **thread create/exit**, **syscalls** (`catch syscall`), **C++/SEH/CLR exceptions** (first-chance vs. unhandled), **POSIX signals**, **Windows messages** (`WM_COMMAND` in OllyDbg/x64dbg), **DOM mutations / XHR / Event Listeners** (Chrome DevTools). |
| **Function / Regex / Wildcard BP** | Sets breakpoints across all symbols matching a pattern | `rbreak` in GDB, API category breakpoints in OllyDbg/x64dbg. |
| **Symbolic / Deferred BP** | Pending breakpoint resolved lazily when a dynamically loaded module loads | Essential for plugins, DLLs, and shared objects. |

---

## 4. State Inspection Views (The Core UI Panels)

Classic assembly debuggers popularized the dense **4-pane CPU layout** (OllyDbg/x64dbg), while source debuggers center on editors + structured trees. Modern hybrid debuggers (RAD Debugger, Visual Studio, Cutter, Ghidra) unify both:

### A. Code & Disassembly Views
* **Source Code View**: Syntax highlighting, inline variable values displayed right next to code lines (JetBrains/VS Code), execution pointer & call-site markers, hover tooltips (DataTips) that can be **pinned** to the canvas.
* **Disassembly View**: Configurable syntax (Intel, AT&T, MASM, IDEAL), live opcode bytes, automatic symbol & API argument resolution, **jump/branch arrows** in the left gutter (showing whether a conditional jump will be *taken* or *not taken* based on current CPU flags), and **instruction token highlighting** (clicking `RAX` highlights every occurrence of `RAX` in view).
* **Mixed Source + Assembly View**: Interleaved source lines with the exact machine instructions generated for each line.
* **Decompiler View**: Synchronized pseudo-C output side-by-side with disassembly and live variable values (IDA Hex-Rays, Ghidra, Binary Ninja, Cutter/r2ghidra, Snowman plugin in x64dbg).
* **Control Flow Graph (CFG)**: Basic-block graph with true/false branch edges, minimap, zoom/pan, and live path coloring (IDA, x64dbg, Cutter, Binary Ninja).
* **Integrated Instruction Reference**: Hover or side-panel showing architecture documentation for the selected mnemonic/flags (x64dbg).

### B. CPU Registers & Flags
* **Full Register Bank**: General-purpose (64/32/16/8-bit aliases), instruction/stack/base pointers, segment registers, FPU/x87, MMX, SSE/AVX/AVX-512 (`XMM`/`YMM`/`ZMM` viewed as floats, doubles, ints, or lanes), and control/debug registers.
* **Change Highlighting**: Registers modified by the last instruction highlight in red/accent color.
* **Smart Pointer Dereferencing ("Telescope" / Context-Sensitive Registers)**: Automatically shows what a register points to — e.g., `RAX = 0x7fff1234 -> 0x5555abcd -> "Hello world"` or `<libc!printf>` (OllyDbg, x64dbg, **pwndbg**, **GEF**).
* **Individual Flag Toggles**: Clickable bits (`ZF`, `CF`, `SF`, `OF`, `PF`, `DF`) to flip branches on the fly (e.g., toggling `ZF` to invert a `JZ`/`JNZ`).

### C. Memory, Hex & Stack Inspection
* **Multi-Format Hex Dump**: View memory as hex bytes, ASCII, UTF-8/UTF-16/Unicode, signed/unsigned integers (8/16/32/64-bit), IEEE floats/doubles, or disassembly; supports multiple independent dump tabs synced to expressions (e.g., "Lock Dump 2 to `RSP`").
* **Dynamic Stack View**: Live view anchored at `SP`/`RSP` with return address annotations, saved frame pointers, stack arguments, and stack canaries.
* **Memory Map (Virtual Address Space)**: Table of all mapped regions (`vmmap` / `/proc/pid/maps` / `VirtualQueryEx`) showing base address, size, permissions (`R`/`W`/`X`), backing file/module, and section names (`.text`, `.data`, `.bss`, `[heap]`, `[stack]`).
* **Heap Inspector**: Allocator-aware visualization of chunks, bins (tcache, fastbins, unsorted, small/large bins in glibc `ptmalloc`, jemalloc, Windows Heap), freed vs. allocated blocks, metadata corruption checks, and memory leak snapshots (**pwndbg**, **GEF**, WinDbg `!heap`, Visual Studio Heap Profiler, Chrome Heap Snapshots).
* **Struct / Type Overlay in Memory**: Cast any raw memory address to a C struct/array and browse fields interactively (RAD Debugger, IDA, WinDbg `dt`, GDB `p *(MyStruct*)0x...`).

### D. Variables, Watches & Custom Data Visualizers
* **Locals & Autos**: Automatically display variables in the current scope (plus Visual Studio's *Autos*, which displays variables referenced on the current and previous lines, and function return values).
* **Watch Window & Expression Evaluator**: Rich C/C++/target-language expression evaluation, arithmetic, pointer dereferencing, array slicing (`ptr, 10` in Visual Studio / RAD Debugger), format specifiers (`,x` hex, `,b` binary, `,s` string, `,hr` HRESULT, `,err` errno).
* **Custom Data Visualizers / Pretty Printers**:
  * **Visual Studio Natvis** (`.natvis` XML rules)
  * **GDB Python Pretty-Printers** & **LLDB Type Summaries / Synthetic Children**
  * **RAD Debugger Type Views** (custom inline UI renderers: view a pointer + width + height directly as a **2D bitmap/image**, **color swatch**, **table**, **audio waveform**, or **2D/3D plot**!)
  * **Visual Studio / JetBrains Visualizers**: Built-in viewers for JSON, XML, HTML, tabular datasets, bitmaps/textures (Image Watch), and strings.
* **Object IDs / Tracking Instances**: Assign a persistent handle (`$1`, Make Object ID) to a heap object so you can track it even after leaving the current scope.

### E. Call Stack & OS Internals
* **Call Stack / Backtrace**: Frame unwinding via DWARF `.eh_frame`/`.debug_frame`, PDB/FPO, or frame-pointer heuristic; click any frame to switch variable/register context; inspect inlined frames and tail calls.
* **Modules / Loaded Libraries**: Base addresses, entry points, image sizes, symbol load status (PDB/DWARF/stripped), security mitigations (**ASLR/PIE, DEP/NX, RELRO, Stack Canaries, CFG, SafeSEH** — like `checksec` in pwndbg/GEF).
* **OS Objects View**: Open file descriptors / Windows handles, active TCP/UDP sockets, loaded environment variables, SEH (Structured Exception Handler) chain, TEB/PEB (Windows), GOT/PLT tables (Linux ELF), and Windows messages/windows tree.

---

## 5. Binary Analysis, Reverse Engineering & Search

Features pioneered by **OllyDbg**, **IDA Pro**, **x64dbg**, **Ghidra**, and **Binary Ninja** (essential when source code is unavailable):

* **Static + Dynamic Code Analysis**: Automatically identify procedure boundaries, loops, `switch`/jump tables, calling conventions, stack frame sizes, constants, and function signatures.
* **Cross-References (XRefs)**: Find all callers of a function, all references to a string, constant, global variable, or imported API call ("Find Intermodular Calls" / "Search for All Referenced Text Strings" in OllyDbg/x64dbg).
* **Pattern & Masked Byte Search**: Search memory or code for exact bytes, masked hex signatures (`48 8B ?? ?? E8 ?? ?? ?? ??`), wildcard instruction sequences (e.g., `MOV R32, [R32+CONST]`), or regex strings across all memory regions.
* **Library / Signature Recognition**: Identify statically linked library functions in stripped binaries (IDA FLIRT signatures, OllyDbg object file scanning).
* **Import Reconstruction & Unpacking Tools**: Dump a running process from memory to disk and rebuild its Import Address Table (Scylla integrated in x64dbg, OllyDumpEx).
* **Annotations & Bookmarking**: User-defined labels, inline comments, function descriptions, bookmarks, and color-coded instruction ranges stored in the session DB.
* **Built-In Emulation / Symbolic Analysis**: Emulate a snippet of instructions in isolation (e.g., via Unicorn Engine in GEF/pwndbg) without mutating live process state, or inspect ROP gadgets.

---

## 6. Live Mutation, Patching & Hot Reload

* **Live Register & Memory Editing**: Directly edit registers, flags, variables, or raw hex bytes while paused.
* **Inline Assembler & Binary Patching**: Assemble new instructions directly over existing ones (auto-padding with `NOP`s), NOP out checks, track all patches in a **Patch Manager** (toggle/revert individual patches), and **export/save patched executable** back to disk (signature feature of **OllyDbg** and **x64dbg**).
* **Function Invocation (Call Injection)**: Evaluate arbitrary functions in the debuggee's address space from the debugger console (`call my_helper(x)` in GDB/LLDB, Immediate Window in Visual Studio).
* **Edit and Continue / Hot Reload**: Modify source code while paused, incrementally recompile just the changed function, hot-patch the live binary in memory, and keep stepping without restarting (Visual Studio, JetBrains, Live++, Chrome DevTools live JS edit).
* **Anti-Anti-Debugging (Stealth)**: Hide debugger presence from target checks — e.g., clearing `PEB.BeingDebugged` / `NtGlobalFlag`, spoofing `RDTSC` timing, masking `ptrace` or `NtQueryInformationProcess` (x64dbg ScyllaHide, OllyDbg PhantOm/StrongOD).

---

## 7. Concurrency, Multi-Thread, Async & Multi-Process Debugging

* **Thread List & Control**: Inspect all threads (TID, name, state, priority, entry point, CPU time, last error), switch active thread, and **Freeze / Suspend / Thaw** individual threads to isolate race conditions.
* **Scheduler Locking**: Step a single thread while keeping all other threads frozen (`set scheduler-locking on` in GDB).
* **Parallel Stacks / Merged Thread Graph**: Visual graph merging identical call-stack prefixes across dozens or hundreds of threads, highlighting deadlocks and lock waits (Visual Studio's iconic **Parallel Stacks** window, JetBrains).
* **Parallel Watch**: Evaluate the same watch expression simultaneously across every thread in a single table.
* **Async / Coroutine / Promise Call Stacks**: Stitch logical call stacks across `async`/`await`, futures, goroutines, and callbacks so you see *what scheduled* the current task (Visual Studio, Chrome DevTools, JetBrains, Delve for Go).
* **Deadlock & Race Detection Integration**: Visualize mutex ownership graphs, wait chains, and integrate with ThreadSanitizer / AddressSanitizer traps.
* **Multi-Process Debugging**: Debug client + server or parent + worker processes in one unified session with cross-process step-in (e.g., over RPC/IPC).

---

## 8. Tracing, Recording & Time-Travel Debugging (TTD)

* **Run Trace / Instruction Tracing**: Automatically single-step while recording every executed instruction, changed registers, and memory accesses until a stop condition is met (OllyDbg Run Trace, x64dbg Trace Record).
* **Code Coverage / Trace Highlighting**: Colorize executed instructions/basic blocks in disassembly & CFG (x64dbg Trace Coverage, Lighthouse/bncov) to perform **differential debugging** (compare a passing run vs. failing run).
* **Hardware Branch Tracing**: Low-overhead recording using **Intel PT (Processor Trace)**, **Intel LBR (Last Branch Record)**, or **ARM CoreSight ETM** (GDB `record btrace`, LLDB Trace).
* **Deterministic Record & Replay / Time-Travel Debugging**:
  * Record an entire execution (including nondeterministic syscalls, thread scheduling, and I/O) once, then replay deterministically forwards and backwards forever.
  * Combine **Reverse Continue + Hardware Watchpoint** to instantly jump backwards to the exact instruction that corrupted a memory location!
  * Notable engines: **`rr`** (Linux), **Pernosco** (web UI on top of `rr` with omniscient dataflow queries — "show me every write to this variable across all time"), **WinDbg TTD** (with LINQ-style SQL/JS queries over execution history: `dx @$cursession.TTD.Calls("kernel32!CreateFileW")`), **Undo / UDB**, and **Replay.io** (for browsers/Node.js).
* **Checkpoints / Snapshots**: Fork/snapshot process memory state at key points to branch and test alternate paths without restarting (`checkpoint` / `restart` in GDB, VM snapshots in QEMU/Bochs).

---

## 9. Profiling, Diagnostics & Production Debugging

Modern debuggers increasingly blur the line between debugging and observability:

* **Inline PerfTips**: Show elapsed wall-clock time right next to the line you just stepped over (Visual Studio).
* **Integrated CPU & Memory Diagnostics Timeline**: Live graphs of CPU usage, heap allocations, GC pauses, and diagnostic events aligned with breakpoint hits (Visual Studio Diagnostic Tools, Xcode Instruments, Chrome DevTools Performance).
* **Non-Breaking Production / Snapshot Debugging**: Attach to live cloud/production servers, capture a copy-on-write **Snapshot** (Snappoint) or inject dynamic **Logpoints** in milliseconds with near-zero downtime (Visual Studio Snapshot Debugger, Lightrun, Rookout).

---

## 10. Extensibility, Automation, Protocols & Modern UX

* **Command Console / REPL**: Full CLI access alongside GUI (GDB console, LLDB REPL, WinDbg command bar, x64dbg command bar, VS Immediate Window) with tab completion, command history, and aliases.
* **Embedded Scripting Engines**:
  * Python API (**GDB**, **LLDB**, **IDA**, **Binary Ninja**, **Cutter**)
  * JavaScript / NatVis / Data Model (`dx` LINQ queries in **WinDbg**)
  * Dedicated macro/script languages (**OllyScript**, **x64dbg script** with built-in script debugger)
* **Plugin Architecture & Ecosystem**: Native C/C++ or Python plugin SDKs (OllyDbg's legendary plugin ecosystem, x64dbg plugins, IDA/Ghidra plugins).
* **Standardized Debug Protocols**:
  * **DAP (Debug Adapter Protocol)** — JSON-RPC standard decoupling any UI (VS Code, Neovim, Emacs, Zed) from any debug backend.
  * **GDB/MI (Machine Interface)** & **GDB Remote Serial Protocol (RSP)** — structured machine-readable interfaces for frontends and remote stubs.
* **Modern Ergonomics & UX (e.g., RAD Debugger, Visual Studio, JetBrains, DevTools)**:
  * Instant symbol loading & cached debug info formats (e.g., RAD Debugger's custom **RDI** format converting PDB/DWARF on demand).
  * Fuzzy command palette (`Ctrl+P` / `Ctrl+Shift+P`), customizable dockable/tiling layouts, saved perspectives (e.g., "Source Layout" vs. "Assembly/Reversing Layout"), themes, and full keyboard-first navigation.
  * **AI-Assisted Debugging**: Automated crash/exception root-cause explanations, call stack summarization, smart conditional breakpoint suggestions, and variable anomaly analysis (Visual Studio Copilot, Chrome DevTools AI Assistance).

---

## Feature Comparison Matrix Across Major Debuggers

| Feature Category | OllyDbg (Classic) | x64dbg | GDB + pwndbg/GEF | WinDbg (Preview) | Visual Studio / JetBrains | RAD Debugger | Time-Travel (`rr`/Pernosco/TTD) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **Primary Focus** | 32-bit x86 Reversing | 32/64-bit Win Reversing | Linux/Cross CLI & Exploit | Win User + Kernel + TTD | Source IDE Debugging | Ultra-fast Native GUI | Deterministic Replay |
| **Source-Level Debugging** | Minimal | Basic | Strong | Good | Best-in-class | Strong | Strong |
| **Disassembly + Jump Arrows** | Iconic | Iconic + CFG | Basic (Context pane) | Basic | Basic | Strong | Via UI/GDB |
| **Memory/Page Breakpoints** | Built-in | Built-in | Manual/Workaround | Via `ba`/page | Data BPs only | Hardware Data BPs | Unlimited in replay |
| **Live Patching & Export EXE** | Built-in + Manager | Built-in + Scylla | Live mem only | Live mem only | Edit & Continue | Planned / Live mem | Read-only replay |
| **Heap / Security Mitigations** | Via plugins | Via plugins | Best-in-class | Strong (`!heap`) | Memory Profiler | Memory/Type Views | Queryable across time |
| **Custom Data Visualizers** | None | Basic | Python Pretty-Printers | NatVis + `dx` | NatVis + Rich UI | Native Graphical Views | Omniscient Dataflow |
| **Parallel Stacks / Async** | Threads table | Threads table | Thread list | `!uniqstack` | Best-in-class | Thread/Process tree | Full thread timeline |
| **Reverse / Time-Travel** | Run Trace (forward) | Trace Record | Slow SW / Intel PT | Best-in-class (TTD) | Enterprise / Plugins | Planned | Core Purpose |
| **Scripting / Plugins** | C Plugins + OllyScript | C++ Plugins + Script | Python API | JS / C++ / `dx` | Extensions | IPC + Config | Python / JS / Web Query |

---

## Architectural Takeaway (Building a Debugger UI over GDB)

If you are designing a **GDB-based graphical debugger UI** (such as `Archer`), features naturally fall into three implementation tiers:

1. **Direct GDB/MI + RSP Tier (Out-of-the-Box)**: Execution control, source/disassembly views, registers + diff highlighting, software/hardware breakpoints, watchpoints, catchpoints, call stack, threads, variables/watches, memory hex view, and console REPL.
2. **GDB Python API + Frontend Intelligence Tier (High-Impact Differentiators)**: OllyDbg/x64dbg-style **jump arrows & token highlighting**, **pointer telescoping** (pwndbg-style), **virtual memory map (`vmmap`) & security mitigations (`checksec`)**, **heap chunk visualizer**, **Control Flow Graph** (via Capstone/objdump + graph layout), **custom graphical data visualizers** (images/plots/tables like RAD Debugger), **Parallel Stacks** (merging `thread apply all bt`), and **binary patch tracking**.
3. **Auxiliary Backend Tier (Advanced)**: **Time-travel debugging** by pointing the GDB frontend at an `rr replay` GDB server (works almost transparently with GDB/MI!), **decompilation** via Ghidra headless/Rizin bridge, and **Intel PT trace coverage** visualization.
