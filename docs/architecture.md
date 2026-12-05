# `gdb-ui` — Technical Architecture & Protocol Specification

**Target Platform:** macOS 14+ (Sonoma), Apple Silicon & Intel  
**UI Stack:** SwiftUI Shell (`@Observable`) + AppKit (`NSView` / CoreText / CoreGraphics) Dense Canvases  
**Architecture:** Frontend-First, Pluggable In-Process `DebuggerBackend` Swift Packages  
**Initial Backends:** `BackendMock` (UI ergonomics & testing) + `BackendGDBMI3` (QEMU / OSDev / Kernel & Cross/Remote GDB)

---

## 1. Repository & Swift Package Module Layout

Separating the app into strict Swift Packages guarantees **zero GDB-specific leakage into the UI**, fast incremental builds, and headless `swift test` coverage for the MI3 parser, diff engine, and backend contract.

```text
gdb-ui/
├── App/                              # Minimal Xcode App target (Info.plist, entitlements, assets)
│   └── GDBUIApp.swift                # Wires SwiftUI scenes + registers available backends
├── Packages/
│   ├── DebuggerCore/                 # Pure Swift (NO AppKit/SwiftUI, NO GDB strings)
│   │   ├── Protocol/
│   │   │   ├── DebuggerBackend.swift         # Pluggable backend protocol + Capabilities
│   │   │   ├── BackendRegistry.swift         # Registers & instantiates backend drivers
│   │   │   └── DebugEvent.swift              # Normalized async event stream
│   │   ├── Models/
│   │   │   ├── Address.swift                 # 64-bit address, arch width, formatting
│   │   │   ├── TargetConfig.swift            # Launch / Remote TCP / Symbol / Arch config
│   │   │   ├── RegisterModels.swift          # Register groups (GPR, Flags, SIMD, System/Ctrl)
│   │   │   ├── DisassemblyModels.swift       # Instructions, opcodes, CFG/jump arrow edges
│   │   │   ├── SourceModels.swift            # File, line, source↔PC range map
│   │   │   ├── MemoryModels.swift            # Sparse memory chunks, regions, watchpoints
│   │   │   ├── StackModels.swift             # Frames, Threads / vCPU Cores
│   │   │   ├── BreakpointModels.swift        # SW, HW (hbreak), Watchpoint, Logpoint
│   │   │   └── VariableModels.swift          # Lazy tree variable objects
│   │   ├── Engine/
│   │   │   ├── DebugSessionController.swift  # Coordinates backend + coalesced refresh + cancellation
│   │   │   ├── DiffEngine.swift              # Computes register/var/memory diffs between stops
│   │   │   ├── BranchAnalyzer.swift          # Computes jump arrow tracks & taken/not-taken flags
│   │   │   └── NavigationHistory.swift       # Browser-style Back/Forward address history
│   │   └── Tests/                            # Unit tests for DiffEngine, BranchAnalyzer, etc.
│   │
│   ├── BackendGDBMI3/                # Depends ONLY on DebuggerCore
│   │   ├── MI3/
│   │   │   ├── MI3Lexer.swift                # Zero-copy UTF-8 scanner
│   │   │   ├── MI3Parser.swift               # Recursive-descent MI3 record parser
│   │   │   ├── MI3Record.swift               # Result, Async (*stopped), Stream (~/@/&) AST
│   │   │   └── MI3Transport.swift            # Process/SSH pipe + token multiplexer actor
│   │   ├── GDBMI3Backend.swift               # Conforms to DebuggerBackend
│   │   ├── ArchitectureMaps/                 # x86_64 (16/32/64) & AArch64 register/flag decoders
│   │   ├── QEMUSupport.swift                 # monitor info mem, xp, system_reset, vCPU mapping
│   │   └── Tests/                            # Golden MI3 transcript & parser fuzz tests
│   │
│   ├── BackendMock/                  # Depends ONLY on DebuggerCore
│   │   ├── MockBackend.swift                 # Instant, deterministic in-memory debugger
│   │   └── Fixtures/                         # Sample AArch64 & x86_64 kernel traces + ELF/source
│   │
│   └── DebuggerUI/                   # Depends ONLY on DebuggerCore (SwiftUI + AppKit)
│       ├── State/
│       │   ├── DebugStore.swift              # @Observable @MainActor session core: lifecycle, execution, navigation, tiered refresh
│       │   ├── DebugSession.swift            # Narrow protocol feature stores use to reach the core
│       │   ├── SessionModels.swift           # SessionStatus
│       │   └── Features/                     # One @Observable store per domain (Breakpoints, Variables, Source, …)
│       ├── Shell/                            # SwiftUI: MainWindow, Toolbar, CommandPalette, Popovers
│       │   └── Workspace/                    # Perspectives as data: WorkspaceComponent, LayoutNode, PerspectiveRegistry
│       ├── Panels/                           # SwiftUI: Registers, Locals, CallStack, Threads, BPs, Console
│       └── Canvases/                         # AppKit (NSView + CoreText/CoreGraphics)
│           ├── SourceCanvasView.swift        # Virtualized syntax-highlighted source + inline values
│           ├── DisassemblyCanvasView.swift   # Virtualized asm + jump arrow gutter + token highlight
│           ├── HexGridView.swift             # Virtualized 64-bit hex/ASCII/type editor
│           └── StackCanvasView.swift         # Live SP-anchored stack with frame/symbol badges
└── docs/
    ├── roadmap.md
    └── architecture.md
```

```mermaid
flowchart TB
    App["GDBUIApp (Xcode Target)"]
    UI["DebuggerUI\n(SwiftUI Shell + AppKit Canvases)"]
    Core["DebuggerCore\n(DebuggerBackend Protocol, Models, DiffEngine)"]
    MI3["BackendGDBMI3\n(MI3 Parser, Transport, QEMU/Cross GDB)"]
    Mock["BackendMock\n(Sample AArch64/x86_64 Kernel Traces)"]
    Future["Future Backends\n(BackendLLDB / BackendDAP / BackendRR)"]

    App --> UI
    App --> MI3
    App --> Mock
    App -.-> Future
    UI --> Core
    MI3 --> Core
    Mock --> Core
    Future -.-> Core
```

---

## 2. Pluggable `DebuggerBackend` Swift Protocol

The contract is designed so **every UI view works identically** whether backed by `BackendMock`, `BackendGDBMI3`, or a future `BackendLLDB` / `BackendDAP`. Backends declare optional powers through `BackendCapabilities` so the UI gracefully enables or hides specialized features (like QEMU `monitor` commands or Reverse Stepping).

```swift
public struct BackendCapabilities: OptionSet, Sendable {
    public let rawValue: UInt64
    public init(rawValue: UInt64) { self.rawValue = rawValue }

    public static let hardwareBreakpoints  = Self(rawValue: 1 << 0) // hbreak (crucial for QEMU/boot)
    public static let hardwareWatchpoints  = Self(rawValue: 1 << 1)
    public static let mixedDisassembly     = Self(rawValue: 1 << 2)
    public static let memoryWrite          = Self(rawValue: 1 << 3)
    public static let registerWrite        = Self(rawValue: 1 << 4)
    public static let setNextStatement     = Self(rawValue: 1 << 5)
    public static let rawConsole           = Self(rawValue: 1 << 6)
    public static let monitorCommands      = Self(rawValue: 1 << 7) // QEMU/OpenOCD `monitor ...`
    public static let physicalMemoryRead   = Self(rawValue: 1 << 8) // QEMU `monitor xp` / phys mem
    public static let dynamicArchSwitch    = Self(rawValue: 1 << 9) // x86 16->32->64 mode switch
    public static let symbolRelocation     = Self(rawValue: 1 << 10) // add-symbol-file (higher-half/LKM)
    public static let reverseExecution     = Self(rawValue: 1 << 11) // Future rr / record
}

public protocol DebuggerBackend: Actor {
    var id: String { get }
    var displayName: String { get }
    var capabilities: BackendCapabilities { get }

    /// Normalized asynchronous lifecycle & state-change events
    var events: AsyncStream<DebugEvent> { get }

    // MARK: - Session & Target Lifecycle
    func connect(config: TargetConnectionConfig) async throws -> SessionInfo
    func disconnect(killTarget: Bool) async throws
    func loadSymbols(path: String, textOffset: Address?) async throws
    func setArchitecture(_ arch: TargetArchitecture) async throws

    // MARK: - Execution Control
    func continueExecution() async throws
    func interrupt() async throws
    func stepOver(granularity: StepGranularity) async throws   // .sourceLine | .instruction
    func stepInto(granularity: StepGranularity) async throws
    func stepOut() async throws
    func runToAddress(_ address: Address) async throws
    func setProgramCounter(_ address: Address) async throws

    // MARK: - Breakpoints & Watchpoints
    func addBreakpoint(_ spec: BreakpointSpec) async throws -> Breakpoint
    func removeBreakpoint(id: BreakpointID) async throws
    func setBreakpointEnabled(id: BreakpointID, enabled: Bool) async throws
    func setBreakpointCondition(id: BreakpointID, condition: String?) async throws
    func listBreakpoints() async throws -> [Breakpoint]

    // MARK: - Inspection (Snapshots)
    func fetchThreads() async throws -> [ThreadInfo]           // In QEMU: vCPU cores
    func selectThread(id: ThreadID) async throws
    func fetchStackFrames(threadID: ThreadID, range: Range<Int>) async throws -> [StackFrame]
    func fetchRegisters(threadID: ThreadID, frameIndex: Int) async throws -> [RegisterValue]
    func writeRegister(name: String, value: RegisterData) async throws

    // MARK: - Disassembly & Source Mapping
    func disassemble(range: DisassemblyRange, mode: DisassemblyMode) async throws -> [DisassemblyItem]
    func resolveSourceLocation(address: Address) async throws -> SourceLocation?
    func resolveAddress(file: String, line: Int) async throws -> [Address]

    // MARK: - Memory & Virtual Maps
    func readMemory(address: Address, count: Int, space: MemorySpace) async throws -> MemoryChunk
    func writeMemory(address: Address, bytes: Data) async throws
    func fetchMemoryRegions() async throws -> [MemoryRegion]   // ELF sections + QEMU info mem

    // MARK: - Variables & Expressions
    func fetchLocals(threadID: ThreadID, frameIndex: Int) async throws -> [VariableNode]
    func createWatch(expression: String, frameIndex: Int) async throws -> VariableNode
    func expandVariable(handle: VariableHandle) async throws -> [VariableNode]
    func updateVariables() async throws -> [VariableDelta]
    func evaluateExpression(_ expr: String, frameIndex: Int) async throws -> EvalResult

    // MARK: - Raw Console & Target Monitor
    func executeConsoleCommand(_ command: String) async throws -> String
    func executeMonitorCommand(_ command: String) async throws -> String
}
```

### Normalized `DebugEvent` Stream
```swift
public enum DebugEvent: Sendable {
    case connected(SessionInfo)
    case running(threadID: ThreadID?)
    case stopped(StopInfo)                  // reason, PC, threadID, signal/exception, hitBreakpointID
    case threadsChanged([ThreadInfo])
    case breakpointsChanged([Breakpoint])
    case symbolsLoaded(SymbolModule)
    case consoleOutput(ConsoleStream, String) // .debugger | .target | .log | .monitor
    case disconnected(reason: String?)
    case error(BackendError)
}
```

---

## 3. Core Data Models, State Store & Diff Engine

### Architecture-Aware Register Grouping (Tailored for OSDev / Kernel)
Instead of dumping 150 flat registers into a single scrolling list, `DebuggerCore` classifies registers into collapsible, ergonomic banks:
* **General Purpose**: `rax`–`r15` / `rip` / `rsp` (x86_64) or `x0`–`x30` / `sp` / `pc` (AArch64)
* **Flags (Decoded Bitfields)**:
  * x86_64 `RFLAGS`: clickable `CF`, `PF`, `AF`, `ZF`, `SF`, `TF`, `IF`, `DF`, `OF`, `IOPL`
  * AArch64 `CPSR/PSTATE`: clickable `N`, `Z`, `C`, `V`, `D`, `A`, `I`, `F`, plus decoded **Current EL (`EL0`–`EL3`)** badge!
* **System & Control Registers (Kernel Essential)**:
  * x86_64: `CR0` (decoded `PG`/`PE`/`WP`), `CR2` (page fault linear addr), `CR3` (PML4 physical base), `CR4`, `EFER`, `GDTR`, `IDTR`, `CS/DS/SS/FS/GS`
  * AArch64: `SCTLR_EL1`, `TTBR0_EL1`, `TTBR1_EL1`, `TCR_EL1`, `MAIR_EL1`, `VBAR_EL1`, `ELR_EL1`, `ESR_EL1` (decoded Exception Class!), `FAR_EL1` (fault addr)
* **SIMD / FP**: `XMM0–15` / `V0–V31` with inline view toggle (`hex` | `f32×4` | `f64×2` | `u32×4`).

### Coalesced Refresh & Diff Pipeline (Why the UI Feels 120Hz Instant)

When `*stopped` arrives from the backend, `DebugSessionController` runs a **tiered, cancellable refresh** (if the user presses `F8` again 40ms later, in-flight low-priority fetches cancel immediately):

```mermaid
sequenceDiagram
    participant User
    participant Store as DebugStore (@MainActor)
    participant Ctrl as DebugSessionController (Actor)
    participant Diff as DiffEngine
    participant Backend as GDBMI3Backend

    User->>Store: Step Instruction (ni / F8)
    Store->>Ctrl: stepOver(.instruction)
    Ctrl->>Backend: -exec-next-instruction
    Backend-->>Ctrl: *running
    Ctrl-->>Store: state = .running (debounced 80ms spinner)
    Backend-->>Ctrl: *stopped (addr=0xFFFF8000001024A8, thread=1)

    par Tier 1 — Immediate Critical Frame (<15ms)
        Ctrl->>Backend: fetchRegisters + disassemble(around PC) + fetchStack(0..20)
    end
    Ctrl->>Diff: diff(prevSnapshot, newSnapshot)
    Diff-->>Store: Apply PC, Changed Regs, Jump Arrows, Source Line (Instant Paint)

    par Tier 2 — Visible Secondary Panels (Cancellable)
        Ctrl->>Backend: updateVariables + readMemory(activeHexAddr) + readMemory(SP)
    end
    Diff-->>Store: Apply Changed Vars, Stack & Hex Diffs
```

> [!TIP]
> **Anti-Flicker Debounce:** During rapid single-stepping (`F7`/`F8` held down), the UI waits ~80ms before graying out panels or showing a "Running" badge. Because QEMU instruction steps complete in 2–10ms, the display stays rock-solid with zero flicker while values update fluidly at 60–120fps.

---

## 4. `BackendGDBMI3` — Protocol & QEMU/OSDev Mapping

### MI3 Wire Protocol Mechanics
1. **Launch Command**:
   ```bash
   aarch64-elf-gdb --interpreter=mi3 --quiet --nx
   # or x86_64-elf-gdb / gdb-multiarch / ssh devbox gdb --interpreter=mi3
   ```
   *(User configures per-profile GDB binary path with automatic discovery in `/opt/homebrew/bin` and `$PATH`.)*
2. **Token Multiplexing**: Every outgoing command gets a monotonic numeric prefix (`1042-data-list-register-values x`), matched deterministically against `1042^done,...` or `1042^error,...`, completely separating command responses from unsolicited async notifications (`*stopped`, `*running`, `=thread-selected`) and stream output (`~"..."`).
3. **Recursive-Descent MI3 Parser**: Strictly parses the GDB/MI grammar (`result-record`, `async-record`, `stream-record`, nested `tuple {k=v}`, `list [v,...]`, C-escaped `c-string`) with zero regex hacks.

### `DebuggerBackend` → GDB/MI3 & QEMU Command Mapping

| `DebuggerBackend` Method | GDB/MI3 Command(s) | QEMU / OSDev Notes |
| :--- | :--- | :--- |
| `connect(remoteTCP)` | `-file-exec-and-symbols <elf>`<br>`-gdb-set architecture <arch>`<br>`-target-select remote <host>:<port>` | Supports connecting **without** an ELF (pure disassembly mode) or loading multiple relocated ELFs (`add-symbol-file`). |
| `stepOver(.sourceLine)` / `(.instruction)` | `-exec-next` / `-exec-next-instruction` | Respects scheduler-locking toggle so stepping one vCPU doesn't let other QEMU cores race ahead. |
| `stepInto(.sourceLine)` / `(.instruction)` | `-exec-step` / `-exec-step-instruction` | — |
| `addBreakpoint(.hardware)` | `-break-insert -h *0x...` | **Default/1-click option for QEMU** — works in ROM, bootloaders, and read-only mapped kernel pages. |
| `addBreakpoint(.watchpoint)` | `-break-watch` / `-a` / `-r` | Hardware data watchpoints work cleanly in QEMU! |
| `addBreakpoint(.logpoint)` | `-break-insert` + `-break-commands <id> "printf ..." "continue"` | Non-stopping trace logging even inside kernel interrupt handlers. |
| `fetchRegisters` | `-data-list-register-names` (cached per arch)<br>`-data-list-register-values x`<br>`-data-list-changed-registers` | Re-queries register names automatically whenever `setArchitecture` changes (e.g., real mode → long mode). |
| `disassemble(range, .mixed)` | `-data-disassemble -s <start> -e <end> -- 5` | Mode `5` returns source lines interleaved with opcode bytes + assembly instructions. Fallback to mode `2` (opcodes + asm) when no DWARF info exists. |
| `readMemory(.virtual)` | `-data-read-memory-bytes <addr> <len>` | Fast hex byte transfer; catches unreadable/unmapped pages gracefully and marks them `??` in the Hex Grid (never crashes refresh). |
| `readMemory(.physical)` | `-interpreter-exec console "monitor xp/<N>xb <phys>"` | Parses QEMU monitor physical memory dump directly into the Hex Grid! |
| `fetchMemoryRegions` | `info files` (ELF sections) + `monitor info mem` | Merges ELF `.text`/`.rodata`/`.data`/`.bss` with QEMU's live MMU page table mappings (`R/W/X` virtual→physical). |
| `fetchThreads` | `-thread-info` | Maps each QEMU SMP vCPU to a Core badge (`CPU 0`, `CPU 1`, …) with its current PC & EL/mode. |
| `fetchLocals` / `updateVariables` | `-stack-list-variables --simple-values`<br>`-var-create` / `-var-list-children` / `-var-update --all-values *` | Lazy expansion prevents stalling on giant kernel structs (e.g. `task_struct` / page tables). |
| `executeMonitorCommand` | `-interpreter-exec console "monitor <cmd>"` | Powers 1-click QEMU toolbar actions: **Reset VM**, **Dump TLB/Page Tables**, **CPU Info**. |

### Essential QEMU / OSDev Ergonomic Shortcuts (Built-In)
* **Architecture & Mode Switcher Pill** in the toolbar: 1-click switch `x86-16 (Real)` / `x86-32 (Protected)` / `x86-64 (Long)` / `AArch64` — immediately flushes the disassembly & register cache and re-fetches cleanly.
* **Symbol Relocation Sheet**: Add/manage multiple symbol files with load offsets (bootloader + kernel ELF + userland binary) in one list.
* **Virtual vs. Physical Address Toggle** in Hex View: Switch seamlessly between GDB virtual reads and QEMU `monitor xp` physical reads.
* **QEMU Quick Actions Menu**: `System Reset`, `Info Mem (Page Tables)`, `Info Registers`, `Info MTree`.

---

## 5. Frontend UI Component Tree & AppKit/SwiftUI Architecture

### State Ownership (`DebugStore`)
`DebugStore` (`@Observable @MainActor`) is the session core. It owns the backend, the event pump, session status,
execution control, the execution context (PC, frames, threads, selected frame), navigation history, the workspace
selection (perspective and tab-group tabs, from its `PerspectiveRegistry`), the activity indicator, and the tiered `refreshAll` that fetches only what visible views need.

Domain state and domain-local actions live in feature stores it exposes (`State/Features/`):
* `connection: ConnectionStore`: persisted connection config, "Test Connection" diagnostic
* `console: ConsoleStore`: console lines (batched off the main actor), debugger / QEMU monitor commands
* `breakpoints: BreakpointsStore`: breakpoint list and edits
* `registers: RegistersStore`: register snapshot, changed names, register / flag writes
* `variables: VariablesStore`: locals, watches, changed names, hover evaluation
* `disassembly: DisassemblyStore`: listing + branch arrows, mode / syntax / columns, selection and token highlight
* `memory: MemoryStore`: hex dump (base, lock expression, space, diff), stack memory, memory map, value-inspector bytes
* `source: SourceStore`: open tabs, file browser list, search roots, active / PC / highlighted lines

Feature stores reach the core only through the `DebugSession` protocol (backend, status, PC, frame, loading indicator,
console logging, `refreshAll`, source → disassembly sync) and never call each other; cross-feature work such as
`selectFrame`, `selectSourceLine` or `followInHex` is coordinated by `DebugStore`. Each panel container routes its
actions with a `handle(_:)` on the feature store it belongs to, or on `DebugStore` when they span features.

### Component Hierarchy (SwiftUI Shell ↔ AppKit Canvases)

```mermaid
flowchart TB
    Root["MainWindowView (SwiftUI)"]
    Toolbar["UnifiedToolbar (SwiftUI)\nStep Controls · State Pill · Arch Pill · Perspective [1|2|3] · QEMU Menu"]
    Palette["CommandPaletteOverlay (SwiftUI)\nCmd+K: Jump Addr/Symbol/File · Actions · Monitor Cmds"]
    Split["WorkspaceSplitContainer (NSSplitView / SwiftUI)"]

    subgraph Center ["Center Code Area"]
        ModeBar["CodeModeBar: Source | Hybrid Split | Mixed"]
        Src["SourceCanvasView (AppKit NSView + CoreText)\nTree-sitter · Gutter BPs · Inline Values · Hover DataTips"]
        Dis["DisassemblyCanvasView (AppKit NSView + CoreGraphics)\nJump Arrows Gutter · Taken Badge · Token Highlight · Opcodes"]
    end

    subgraph Right ["Right Inspector"]
        Regs["RegistersPanel (SwiftUI Outline/Grid)\nGPR · Clickable Flags · System/CR/EL1 · SIMD · Diff Glow"]
        Vars["LocalsAndWatchesPanel (SwiftUI Outline)\nLazy Var Tree · Inline Format Switcher"]
        Stack["CallStackAndCoresPanel (SwiftUI)\nFrames · SMP vCPU Core Switcher"]
    end

    subgraph Bottom ["Bottom Drawer (Tabbed)"]
        Hex["HexGridView (AppKit NSView)\nMulti-Tab · Lock-to-Reg · Virt/Phys Toggle · Inline Edit"]
        SP["StackCanvasView (AppKit NSView)\nSP-Anchored · Return Addr Badges"]
        Con["ConsolePanel + QemuMonitorPanel (SwiftUI)\nGDB CLI · QEMU Monitor (own drawer tab)"]
        BPs["BreakpointsAndMapPanel (SwiftUI)\nSW/HW BPs · Watchpoints · Memory Map"]
    end

    Footer["ValueInspectorFooter (SwiftUI)\nLive hex / dec / signed / bin / UTF-8 / symbol of current selection"]

    Root --> Toolbar
    Root --> Split
    Root --> Footer
    Root -.-> Palette
    Split --> Center
    Split --> Right
    Split --> Bottom
    Center --> ModeBar
    Center --> Src
    Center --> Dis
    Right --> Regs
    Right --> Vars
    Right --> Stack
    Bottom --> Hex
    Bottom --> SP
    Bottom --> Con
    Bottom --> BPs
```

### Deep-Dive: How the Three AppKit Canvases Deliver 120Hz Ergonomics

1. **`DisassemblyCanvasView` (AppKit `NSView` + CoreText + CoreGraphics)**
   * **Virtualized Row Geometry**: Fixed line height (`18–20pt`, tabular `SF Mono`), renders *only* the ~40–60 visible rows in `dirtyRect`.
   * **OllyDbg/x64dbg Jump Arrow Gutter** (`BranchAnalyzer` in `DebuggerCore`):
     * Scans visible basic block/window branches (`jmp`, `je/jne`, `b`, `b.eq`, `cbz`, etc.).
     * Assigns non-overlapping horizontal lane indices (shortest jumps innermost, longest outermost).
     * Draws crisp vector Bezier/rounded-orthogonal arrows in the left gutter; solid bold arrow for **currently selected or active PC branch**, dashed for unexecuted, **green ✓ / muted ✗ badge** computed live from `RFLAGS` / `PSTATE`.
   * **Token Highlighting**: Clicking any register (`rax`, `x0`) or immediate highlights all matching tokens across visible rows in a soft pill background.
   * **Bidirectional Sync**: Hovering or selecting an instruction posts `navigation.highlightedSourceLine` → `SourceCanvasView` softly highlights the exact C/Rust line (and vice versa).

2. **`SourceCanvasView` (AppKit `NSView` + Tree-sitter)**
   * Renders gutter (line numbers, breakpoint dots, active PC arrow, dim caller-frame arrow) + syntax-colored code + **inline ghost values** at end-of-line (`// len = 42, ptr = 0xffff800000104000`).
   * **Hover DataTip Popover**: 250ms hover over any identifier triggers `evaluateExpression` and opens a native macOS `NSPopover` with expandable fields + a **Pin** button.

3. **`HexGridView` (AppKit `NSView`)**
   * Fixed-width column layout: `Address | 16 Bytes (grouped 4/8) | ASCII/UTF-8`.
   * **Paged Sparse Cache**: Fetches 4KB aligned pages on demand; unmapped addresses display dimmed `??` without error modals.
   * **Live Diff Mask**: Bytes changed since the previous stop highlight in red/amber.
   * **Expression Lock**: Type `rsp`, `x0`, or `&g_kernel_state` in the tab header to automatically re-center the hex view on every step.
   * **Selection → Footer Inspector**: Drag-selecting 1, 2, 4, or 8 bytes instantly updates the bottom **Value Inspector Footer** (`u64`, `i64`, `hex`, `bin`, `f32/f64`, `ASCII`, and endianness toggle).

---

## 6. `BackendMock` — Fast Frontend-First Development Strategy

Because the focus is **building an extraordinary frontend first**, `BackendMock` ships in Phase 0 alongside `DebuggerCore` with **two rich built-in fixtures**:
1. **`aarch64-kernel-boot`**: Simulates a QEMU AArch64 kernel stepping through MMU setup (`TTBR0_EL1`, `SCTLR_EL1`), an exception handler (`ESR_EL1`, `FAR_EL1`), loops with conditional branches (`b.ne`, `cbz`), and 2 SMP vCPU cores.
2. **`x86_64-kernel-paging`**: Simulates an x86_64 kernel page-fault handler (`CR2`, `CR3`, `RFLAGS` flag flips, stack frames, struct pointer dereferencing, and live memory mutations).

This lets us build and polish **every single UI view, jump arrow, diff glow, perspective switch, and keyboard shortcut** at 120fps immediately — and then flip the dropdown from `Mock (AArch64 Kernel)` to `GDB/MI3 (QEMU localhost:1234)` with zero UI code changes.

---

## 7. Next Milestone Breakdown (Implementation Sequence)

1. **Milestone A — Core + Mock + MI3 Engine (`DebuggerCore`, `BackendMock`, `BackendGDBMI3`)**
   * Define `DebuggerBackend` protocol, core models, `DiffEngine`, and `BranchAnalyzer`.
   * Implement `MI3Lexer`, `MI3Parser`, and `MI3Transport` with thorough unit tests on real GDB/QEMU MI3 transcripts.
   * Implement `BackendMock` with AArch64 & x86_64 kernel fixtures.
2. **Milestone B — macOS App Shell + Source-First MVP (`DebuggerUI`, `GDBUIApp`)**
   * Build `DebugStore`, `MainWindowView`, `UnifiedToolbar`, `CommandPalette (Cmd+K)`, `SourceCanvasView`, `LocalsPanel`, `CallStackPanel`, `BreakpointsPanel`, and `ConsoleView`.
3. **Milestone C — Disassembly & Low-Level Ergonomics (Hybrid & Reversing Perspectives)**
   * Build `DisassemblyCanvasView` (with jump arrows + token highlight + Source↔Disasm sync), `RegistersPanel` (GPR + clickable Flags + x86/ARM64 System regs), `HexGridView` (with Virt/Phys toggle & Lock-to-Reg), `StackCanvasView`, and `ValueInspectorFooter`.
4. **Milestone D — Live QEMU End-to-End Verification**
   * Connect `BackendGDBMI3` to live `qemu-system-aarch64` / `qemu-system-x86_64 -s -S`, tune step latency/coalescing, and polish QEMU Quick Actions (`monitor info mem`, `system_reset`, symbol relocation).
