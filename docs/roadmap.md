# `gdb-ui` — Native macOS Architecture, Feature & UI Ergonomics Roadmap

**Vision:** A native, 120Hz **macOS** debugger app built in **Swift (SwiftUI + AppKit)** that delivers a calm, **source-first** debugging experience while dropping effortlessly into an **OllyDbg/x64dbg-grade disassembly, register, and memory workspace**.

---

## 1. Protocol Decision & Critical macOS Reality Check

### Should `gdb-ui` use GDB/MI3 or talk GDB RSP directly?

| Approach | Verdict | Why |
| :--- | :---: | :--- |
| **GDB/MI3 (`gdb --interpreter=mi3`)** | **Primary Choice (Best for GDB)** | Gives structured async stop/running events, `-data-disassemble` (modes 0–5 with mixed source + opcodes), `-var-*` diffing, `-data-list-changed-registers`, memory read/write, and full access to GDB's DWARF parser, expression evaluator, and Python pretty-printers. GDB itself handles **GDB RSP** (`target extended-remote`) for QEMU, `gdbserver`, OpenOCD/J-Link, and `rr`. |
| **Direct GDB RSP (No GDB)** | **Not Recommended as Primary** | RSP is a raw stub wire protocol (read/write bytes & registers, step, traps). It has **no DWARF/symbol parsing, no source line mapping, no expression evaluator, no stack unwinder, and no pretty-printers**. Talking RSP directly means re-implementing GDB from scratch. |
| **Bundled GDB Python Bridge** | **High-Value Companion** | A lightweight `.py` helper auto-loaded into GDB fills MI3 gaps cleanly (virtual memory map, pointer telescoping, glibc heap chunks, binary mitigations) by emitting structured JSON over a custom MI/console command. |

> [!WARNING]
> **Critical macOS Apple Silicon (`arm64`) Reality Check:**
> GNU GDB (even through GDB 18.x) **does not natively debug local Apple Silicon (`aarch64-apple-darwin`) processes**, and local non-Apple debuggers on macOS require manual code-signing + `com.apple.security.cs.debugger` entitlements.
> - **Where GDB on macOS shines:** Remote/cross debugging from your Mac — **Linux VMs / Docker / SSH (`ssh host gdb --interpreter=mi3`)**, **QEMU**, **embedded ARM/RISC-V (`arm-none-eabi-gdb`, `aarch64-elf-gdb`, OpenOCD, J-Link)**, and **`rr replay`** on Linux.
> - **If you also want local macOS native binary debugging:** Keep the frontend decoupled behind a Swift `DebuggerEngine` protocol so a second driver (**`LLDBDriver`** via Apple's pre-signed `xcrun lldb-dap` or `LLDB.framework`) can plug into the exact same macOS UI with zero code-signing friction.

---

## 2. Native macOS Technical Architecture

### Why SwiftUI + AppKit Hybrid (Not Pure SwiftUI)
* **SwiftUI (macOS 14+ / `@Observable`)** for the outer app shell: window chrome, unified toolbar, Settings, Breakpoints/Threads/Call Stack lists, Inspector sidebars, Popovers, and Command Palette (`Cmd+K` / `Cmd+Shift+P`).
* **AppKit (`NSView` / CoreText / CoreGraphics / Metal)** wrapped via `NSViewRepresentable` for high-frequency, high-density debugger canvases:
  1. **Source Code View**: TextKit 2 / custom virtualized `NSView` (smooth 120Hz ProMotion scrolling on 100k-line files, inline ghost variable values, gutter breakpoints, pinned DataTips).
  2. **Disassembly Canvas**: Custom virtualized `NSView` drawing opcode bytes, syntax-colored mnemonics, **OllyDbg/x64dbg branch jump arrows**, taken/not-taken badges, and token highlighting.
  3. **Hex & Memory Editor**: Fixed-grid custom `NSView` with virtual scrolling over sparse 64-bit address spaces, inline hex/ASCII editing, and diff highlights.
  4. **Control Flow Graph (Phase 3)**: Interactive `NSView` / Metal canvas with smooth trackpad pinch-to-zoom and inertia panning.
* **Swift Concurrency Engine**: An `actor GDBMI3Session` managing `Foundation.Process`, non-blocking `FileHandle` / `DispatchIO` pipes, a zero-copy recursive-descent **MI3 parser**, token-based request multiplexing, and **stale-request cancellation** (so rapid F8/Step tapping never queues lag).
* **Distribution**: Non-sandboxed macOS app (Hardened Runtime + Apple Notarization) so it can freely spawn user-installed `gdb`, cross-compilers (`arm-none-eabi-gdb`), `ssh`, or `xcrun lldb-dap` and read arbitrary source trees.

```mermaid
flowchart TB
    subgraph MacApp ["gdb-ui.app (Native macOS — Swift)"]
        subgraph Views ["UI Layer (120Hz Native)"]
            SUI["SwiftUI Shell\n(Toolbar, Perspectives, Lists, Cmd+K, Popovers)"]
            AK["AppKit High-Perf Views\n(Source Editor, Disasm + Jump Arrows, Hex Grid, CFG)"]
        end

        subgraph State ["Reactive Core (@Observable)"]
            Store["DebugStore + DiffEngine\n(Registers, Vars, Stack, Memory Diffs)"]
            Nav["Address & Symbol Navigator\n(Back/Forward History, Synced Cursor)"]
        end

        subgraph Drivers ["DebuggerEngine Protocol (Swift Actors)"]
            MI3["GDBMI3Driver\n(MI3 Parser + Token Queue + Py Bridge)"]
            LLDB["Optional LLDBDriver\n(Apple pre-signed lldb-dap / Local macOS)"]
        end
    end

    subgraph Backends ["Execution & Protocol Targets"]
        LocalGDB["Local / Cross GDB\n(gdb, arm-none-eabi-gdb, aarch64-elf-gdb)"]
        SSHGDB["Remote GDB over SSH\n(Linux VM / Dev Server / rr replay)"]
        RSP["GDB RSP Stubs\n(gdbserver, QEMU, OpenOCD, J-Link)"]
        LocalMac["Local macOS Binary\n(via LLDBDriver)"]
    end

    Views <--> State
    State <--> Drivers
    MI3 <-->|"GDB/MI3 (stdin/stdout)"| LocalGDB
    MI3 <-->|"GDB/MI3 over SSH"| SSHGDB
    LocalGDB <-->|"GDB RSP"| RSP
    LLDB <--> LocalMac
```

---

## 3. Functional Feature Roadmap

```mermaid
flowchart LR
    P0["Phase 0\nMI3 Engine & Shell"] --> P1["Phase 1: MVP\nSource-First Core"]
    P1 --> P2["Phase 2: Hybrid\nDisasm & Low-Level"]
    P2 --> P3["Phase 3: Power\nConcurrency & CFG"]
    P3 --> P4["Phase 4: Next-Gen\nTime-Travel & Visualizers"]
```

### Phase 0 — Foundation: Async GDB/MI3 Core & Native App Shell
* **Swift MI3 Parser & Multiplexer**: Complete, unit-tested parser for MI3 result/async/stream records (`^done`, `*stopped`, `*running`, `=thread-created`, `~"..."`), token matching, graceful error recovery, and request cancellation.
* **Backend Process & Transport Manager**:
  * Auto-discover Homebrew/PATH GDB binaries (`gdb`, `arm-none-eabi-gdb`, `aarch64-elf-gdb`, `riscv64-elf-gdb`).
  * Built-in **SSH GDB launcher** (`ssh user@host gdb --interpreter=mi3`) and **Remote RSP target connector** (`target extended-remote host:port`) so Mac users can debug Linux/QEMU/embedded targets in one click.
  * Separate POSIX PTY (`forkpty`) for target stdin/stdout terminal I/O.
* **Diff Engine**: Snapshot register values and `-var-update` changes on every `*stopped` event to power automatic diff highlighting across every panel.

### Phase 1 — MVP: Source-First Debugging
* **Session Management**: Launch binary (args/env/cwd), attach PID, open core dump, connect remote RSP, and save per-project `.gdbui` profiles (recent targets, breakpoints, watches, layout).
* **Execution Controls**: Run, Continue, Pause, Restart, Stop, Step Over (`next`), Step Into (`step`), Step Out (`finish`), Run to Cursor.
* **Source View (AppKit-backed)**: Syntax highlighting (Tree-sitter for C/C++/Rust/Asm), gutter breakpoint toggles, execution pointer arrow, caller-frame highlight, fuzzy file opener (`Cmd+P`).
* **Breakpoints & Logpoints**: Line/function BPs, inline condition editor, hit-count, temporary one-shot BPs, and Logpoints (GDB command list + auto-continue).
* **Locals, Watches & Call Stack**: Lazy expandable trees via `-var-create` / `-var-update` with GDB Python pretty-printers; clickable Call Stack syncing Source + Locals instantly.
* **Integrated GDB Console**: Full CLI access with history & completion; manual console commands auto-resync GUI state.
* *(Optional macOS Local Bonus)*: Plug in `LLDBDriver` (`xcrun lldb-dap`) if local Apple Silicon binary debugging is desired in Phase 1/2.

### Phase 2 — Disassembly & Low-Level Mastery (OllyDbg / x64dbg Style)
* **3 Instant Code Modes** (`Cmd+Option+D` to cycle):
  1. *Source Only*
  2. *Side-by-Side Synced Source + Disassembly* (hover/click highlights matching source ↔ machine instruction range)
  3. *Interleaved Mixed Source + Assembly* (`-data-disassemble -- 5`)
* **OllyDbg/x64dbg Disassembly Canvas**:
  * **Branch / Jump Arrows** drawn in the left gutter (curved/orthogonal Bezier paths) with live **Taken ✓ / Not Taken ✗** indicators evaluated from current CPU flags.
  * **Instruction Token Highlighting**: Click `x0` / `rax` or an address to highlight every occurrence in view.
  * **Inline Annotations**: Symbol names, PLT/branch targets, and dereferenced ASCII/UTF-8 strings next to instructions.
  * **Instruction Stepping**: Step Instruction Into (`si`), Step Instruction Over (`ni`), Execute Till Return, Set Next Statement (`jump` / edit `PC`/`RIP`).
  * Toggle Intel / AT&T syntax (x86) and raw opcode bytes column.
* **Registers & Flags Inspector**:
  * Categorized tabs: General Purpose, Status Flags (`NZCV` on ARM64 / `EFLAGS` on x86) with **clickable bit toggles**, SIMD/NEON/SSE/AVX vectors formatted as `f32`/`f64`/`u32`/`hex`.
  * **Change Highlighting** + **Smart Pointer Telescoping** (`x0 = 0x7fff... → 0x5555... → "GET /api"` via Python helper).
* **Memory, Stack & Hardware Watchpoints**:
  * **Multi-Tab Hex Editor** with format switcher (`hex`, `u16/u32/u64`, `i32`, `f32/f64`, `UTF-8`), inline byte editing, and **"Lock to Expression"** (e.g., auto-follow `sp`, `x0`, or `buf`).
  * **Dynamic Stack View** anchored at `SP`/`RSP` with return-address & frame annotations.
  * One-click **Hardware Watchpoints** (Read / Write / Read-Write) from any variable, struct member, or hex selection.

### Phase 3 — Concurrency, Binary Analysis & Scale
* **Threads & Parallel Stacks**: Thread list with freeze/scheduler-locking toggle + visual **Parallel Stacks** merged call-tree graph across all threads.
* **Virtual Memory Map (`vmmap`) & Modules**: Filterable region table (`R/W/X` badges, backing file, click to open in Hex/Disasm) + loaded shared libraries & binary mitigations (`PIE`, `NX`, `RELRO`, `Canary`).
* **Control Flow Graph (CFG)**: Toggleable basic-block graph for the current function with macOS trackpad pinch-to-zoom, minimap, and taken-edge coloring.
* **Memory Pattern Search & Annotations**: Fast masked byte/string search (`48 8B ?? ?? E8`) + persistent user comments, renamed labels, and bookmarks per binary.
* **Catchpoints & Heap View**: One-click UI for signals, C++ exceptions, syscalls, library loads, and allocator-aware glibc/heap chunk inspection (via Python helper).

### Phase 4 — Time-Travel, Visualizers & Patching
* **Time-Travel Debugging (`rr replay` over SSH/Local)**: Reverse Continue, Reverse Step, **One-Click "Find Last Writer"** (watchpoint + reverse-continue), and an interactive **Execution Timeline Scrubber**.
* **RAD-Style Graphical Data Visualizers**: View pointers/buffers inline as a **zoomable 2D Bitmap/Texture**, **1D Waveform/Sparkline Plot**, **Bitfield Decoder**, or formatted **JSON/String Viewer**.
* **Inline Assembly Patching**: Assemble replacement bytes, track edits in a **Patch Manager** (toggle/revert), and export patched binaries.

---

## 4. macOS UI & Ergonomics Roadmap (Effortless & Joyful to Use)

Designed to feel like a **first-party Apple Pro app** (clean like Xcode/Instruments, snappy like RAD Debugger, information-dense like x64dbg when asked):

### Ergonomic Principles
1. **Calm by Default, Deep on Demand**: Opens in a clean 4-pane **Source-First** layout. No wall of hex dumps until you toggle Hybrid (`Cmd+2`) or Reversing (`Cmd+3`) mode.
2. **Every Address & Symbol is Alive**:
   * **Hover** any variable, register, or address → rich macOS popover (type, value, hex/dec/bin, dereferenced preview).
   * **Click** → sync-highlight across Source, Disassembly, and Stack.
   * **Cmd-Click / Enter** → follow pointer in Disassembly or Hex, with **Trackpad 2-Finger Swipe / `Cmd+[` `Cmd+]` Back & Forward History** like Safari/Xcode!
3. **Diff-First Visual Hierarchy**: Unchanged registers/variables sit in subtle secondary gray; values mutated by the last step highlight crisply in semantic accent colors.
4. **Zero-Modal Inline Editing**: Double-click a register, hex byte, or breakpoint condition to edit **in place** — no clunky modal dialog boxes.
5. **Native macOS Ergonomics**:
   * Full **Command Palette (`Cmd+K` / `Cmd+Shift+P`)** for jumping to files, symbols, addresses (`0x4012a0`), actions, or switching perspectives.
   * **Trackpad-native gestures**: smooth momentum scrolling, pinch-to-zoom on CFG & Image Visualizers, Force-Touch / Quick Look on variables & memory buffers.
   * **Selectable Keymap Presets**: **macOS/Xcode (`Cmd+Y`, F6/F7/F8)**, **VS Code**, and **OllyDbg/x64dbg (`F2`/`F7`/`F8`/`F9`)**.
   * **Multi-Window & Multi-Monitor**: Tear off Hex Dump, Registers, or CFG into a native floating `NSWindow` on a second display.

### Workspace Perspectives (Switch with `Cmd+1` / `Cmd+2` / `Cmd+3`)

#### `Cmd+1` — Source-First (Default)
```text
+-----------------------------------------------------------------------+
| ● ● ●  [▶] [⏭] [⏬] [⏫] [⏸]   my_app (Paused · main.c:88)   [1|2|3] |
+---------------------------------------------+-------------------------+
|  Source Editor (AppKit + Tree-sitter)       | Locals & Watches        |
|  ● 87   int n = parse_hdr(buf);   // n = 42 | ▾ hdr (Header *) 0x7f.. |
|  ▶ 88   if (n > limit) {          // 42 > 8 |     len = 42  ● changed |
|    89       handle_err(n);                  |     flags = 0x04        |
|                                             +-------------------------+
|                                             | Call Stack / Threads    |
|                                             | ▶ #0 parse()  main.c:88 |
|                                             |   #1 main()   main.c:14 |
+---------------------------------------------+-------------------------+
| [GDB Console]  [Target Terminal]  [Breakpoints]  [Watchpoints]        |
+-----------------------------------------------------------------------+
```

#### `Cmd+2` — Hybrid Source + Disassembly
```text
+-----------------------------------------------------------------------+
| ● ● ●  [▶] [⏭] [⏬] [ni] [si]   PC: 0x4012a4 <parse+20>     [1|2|3] |
+-------------------------+-----------------------------+---------------+
| Source (synced block)   | Disassembly + Jump Arrows   | Registers     |
|    87 int n = ...       | ╭─► 4012a0 ldr w0, [x1]     | x0 0x00002a ● |
|  ▶ 88 if (n > limit)    | │ ▶ 4012a4 cmp w0, #0x8     | x1 0x7fff.. → |
|    89   handle_err(n);  | ╰── 4012a8 b.le 4012a0  ✗   | sp 0x7fff..   |
|                         |     4012ac bl <handle_err>  | N=0 Z=0 C=1   |
+-------------------------+-----------------------------+---------------+
| Hex Dump [Locked: x1]   | Dynamic Stack [SP]          | Console / BPs |
+-------------------------+-----------------------------+---------------+
```

#### `Cmd+3` — Low-Level / Reverse Engineering (Classic 4-Pane)
* **Top-Left**: Full Disassembly / CFG (jump arrows, opcode bytes, inline comments)
* **Top-Right**: Registers + Clickable Flags + Telescoped Pointers
* **Bottom-Left**: Multi-Tab Hex Dump + Virtual Memory Map (`vmmap`)
* **Bottom-Right**: Dynamic Stack View + Call Stack / Modules

### UI Polish Milestones (Synced to Functional Phases)

| UI Milestone | Signature Ergonomic Features |
| :--- | :--- |
| **UI-1 (MVP)** | Native macOS welcome launcher (Local / Remote RSP / SSH GDB presets), unmistakable state pill (*Running / Paused / Crashed*), inline ghost variable values in source, hover DataTips + pinning, `Cmd+K` Command Palette, tabular monospace typography (`SF Mono` / `JetBrains Mono`). |
| **UI-2 (Hybrid)** | Synchronized Source ↔ Disasm range highlighting, OllyDbg jump arrows + taken/not-taken badges, register token highlighting, `Cmd+[`/`]` navigation history, **Live Value Inspector Footer** (highlights selected hex/register as `hex / dec / signed / bin / float / UTF-8` simultaneously), keymap presets. |
| **UI-3 (Scale)** | Customizable split/dockable panes + tear-off windows, unified global search (`Cmd+Shift+F` across source/symbols/disasm/memory), **Plain-English Crash Summary Banner** on `SIGSEGV`/`SIGABRT` (fault address + offending expression + jump link), 120Hz virtualized rendering. |
| **UI-4 (Visual)** | Time-travel timeline scrubber with event markers, inline 2D Image/Waveform visualizers with Quick Look (`Space`), high-contrast Light/Dark/Colorblind-safe macOS themes. |
