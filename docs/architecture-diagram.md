# `gdb-ui` Component Architecture & Connections

This document describes the implemented architecture of `gdb-ui`, its Swift Package Manager module boundaries, internal components, and runtime control/data flows.

---

## 1. System Architecture & Component Connections

```mermaid
flowchart TB
    subgraph AppTarget["GDBUIApp (macOS Executable Target)"]
        AppEntry["GDBUIApp (@main App)\nRegisters backends · Global Menu Shortcuts"]
    end

    subgraph UITarget["DebuggerUI (SwiftUI Shell + AppKit Canvases)"]
        Store["DebugStore (@Observable @MainActor)\nOwns active backend · Event pump · Tiered refresh"]

        subgraph Shell["SwiftUI Shell"]
            MainWin["MainWindowView\nToolbar · Perspectives (⌘1/2/3) · Bottom Drawer"]
            Palette["CommandPaletteOverlay (⌘K)\nJump Addr · Mode Toggles · QEMU Monitor"]
            ConnUI["StartupConnectionView & ConnectionSheet\nBackendConnectionForm · Test / Connect"]
        end

        subgraph Panels["SwiftUI Inspector Panels"]
            RegsPanel["RegistersPanel\nGPR/Sys/SIMD · Clickable Flag Bits · Edit Popover"]
            VarsPanel["LocalsAndWatchesPanel\nVariable Tree · Watch Input"]
            StackCores["CallStackAndCoresPanel\nSMP vCPUs/Threads · Call Frames"]
            StackPanel["StackViewPanel\nSP-Anchored Live Word Dump"]
            BPsPanel["BreakpointsPanel\nSW / HW / Watch / Logpoints"]
            MemMapPanel["MemoryMapPanel\nELF & MMU Regions"]
            ConPanel["ConsolePanel\nGDB CLI + QEMU Monitor"]
            Footer["ValueInspectorFooter\nLive Hex / u64 / i64 / Bin Decoder"]
        end

        subgraph Canvases["AppKit High-Density Canvases (NSViewRepresentable)"]
            SrcCanvas["SourceCanvasView / SourceNSView\nGutter BPs · Active Line · Inline Ghost Values"]
            DisCanvas["DisassemblyCanvasView / DisassemblyNSView\nJump Arrows · Taken Badges · Token Highlight"]
            HexCanvas["HexGridView / HexNSView\n16-Byte Hex + ASCII · Diff Glow · Byte Selection"]
        end
    end

    subgraph CoreTarget["DebuggerCore (Pure Swift — Zero UI / Zero GDB Dependencies)"]
        Proto["DebuggerBackend (Actor Protocol)\nBackendCapabilities · DebugEvent Stream"]
        Registry["BackendRegistry & BackendDescriptor\nThread-safe Backend Factory"]

        subgraph Engine["Core Engines"]
            Diff["DiffEngine & NavigationHistory\nReg/Mem/Var Diffs · Back/Forward Stack"]
            Branch["BranchAnalyzer\nJump Arrow Lanes · Live Flag Evaluation"]
            SrcCache["SourceFileCache (Actor)\nDisk Search Roots -> Backend Virtual Source"]
        end

        subgraph Models["Domain Models & Utilities"]
            CoreModels["Address · TargetArchitecture · RegisterClassifier\nDisassemblyModels · RuntimeModels · TargetConnectionConfig\nGDBPathDetector"]
        end
    end

    subgraph MI3Target["BackendGDBMI3 (Production GDB Driver)"]
        MI3Backend["GDBMI3Backend (Actor)\nImplements DebuggerBackend · MI3/QEMU Command Mapping"]
        MI3Trans["MI3Transport (Actor)\nProcess/Pipe Lifecycle · Token Serializer · 15s Timeout"]
        MI3Parse["MI3Parser & MI3Record AST\nRecursive-Descent UTF-8 MI3 Grammar Parser"]
    end

    subgraph MockTarget["BackendMock (In-Memory Sandbox Driver)"]
        MockDriver["MockBackend (Actor)\nImplements DebuggerBackend · Step/Memory Simulator"]
        Fixtures["MockKernelFixtures\naarch64-kernel-boot · x86_64-kernel-paging"]
    end

    subgraph External["External Processes & OS Resources"]
        GDBProc["Cross-GDB / SSH GDB Process\n--interpreter=mi3 --quiet --nx"]
        RemoteTarget["Remote Target\nQEMU (-s -S) · gdbserver · OpenOCD"]
        LocalFS["Local Filesystem & UserDefaults\nSource Files · ELF Binaries · Saved Config"]
    end

    %% App Wiring
    AppEntry -->|"registers descriptors"| Registry
    AppEntry -->|"creates & injects"| Store
    AppEntry -->|"hosts root scene"| MainWin

    %% UI Shell & State Bindings
    MainWin <-->|"@Bindable state & actions"| Store
    ConnUI <-->|"testConnection / connect"| Store
    Palette -->|"navigation & monitor cmds"| Store
    ConnUI -.->|"auto-discovers binaries"| CoreModels
    ConnUI -.->|"reads descriptors"| Registry

    MainWin --> Panels
    MainWin --> Canvases
    MainWin --> ConnUI
    MainWin -.-> Palette
    Panels <-->|"@Bindable state & actions"| Store
    Canvases <-->|"props down / callbacks up"| Store
    RegsPanel -.->|"decodes flags & EL"| CoreModels

    %% Store -> Core & Persistence
    Store -->|"instantiates backend"| Registry
    Store -->|"diffs stops & history"| Diff
    Store -->|"computes jump arrows"| Branch
    Store -->|"loads source lines"| SrcCache
    Store <-->|"persists last config"| LocalFS
    SrcCache -->|"1. reads local files"| LocalFS
    SrcCache -.->|"2. fallback fetchVirtualSource"| Proto

    %% Store <-> Pluggable Backend Contract
    Store -->|"async commands"| Proto
    Proto -.->|"AsyncStream of DebugEvent"| Store

    %% Backend Implementations
    MI3Backend -.->|"conforms to"| Proto
    MockDriver -.->|"conforms to"| Proto
    MockDriver -->|"loads traces"| Fixtures

    %% GDB/MI3 Internal Pipeline
    MI3Backend -->|"serialized MI3 commands"| MI3Trans
    MI3Trans -->|"parses stdout lines"| MI3Parse
    MI3Parse -->|"MI3Record AST"| MI3Trans
    MI3Trans -.->|"AsyncStream of MI3Record"| MI3Backend
    MI3Trans <-->|"stdin / stdout / stderr Pipes"| GDBProc
    GDBProc <-->|"RSP over TCP / SSH"| RemoteTarget
```

---

## 2. Runtime Control & Data Flow (Step → Stop → Coalesced Refresh)

```mermaid
sequenceDiagram
    participant User
    participant UI as SwiftUI / AppKit Views
    participant Store as DebugStore (@MainActor)
    participant Core as DiffEngine / BranchAnalyzer / SourceFileCache
    participant Backend as GDBMI3Backend (Actor)
    participant Trans as MI3Transport (Actor)
    participant GDB as GDB Subprocess (MI3)

    User->>UI: Click Step / Press Shortcut (e.g. ni)
    UI->>Store: stepOver(granularity: .instruction)
    Store->>Backend: stepOver(.instruction)
    Backend->>Trans: send("-exec-next-instruction")
    Trans->>GDB: 42-exec-next-instruction
    GDB-->>Trans: 42^running
    Trans-->>Backend: MI3CommandResponse (running)
    GDB-->>Trans: *running,thread-id="all"
    Trans-->>Backend: records stream (.execAsync running)
    Backend-->>Store: DebugEvent.running
    Store-->>UI: status = .running

    GDB-->>Trans: *stopped,reason="end-stepping-range",frame={...}
    Trans->>Trans: MI3Parser.parseLine → MI3Record.execAsync
    Trans-->>Backend: records stream (.execAsync stopped)
    Backend-->>Store: DebugEvent.stopped(StopInfo)

    Note over Store: Cancels prior refreshTask and runs 2-tier refresh
    Store->>Backend: Tier 1: fetchThreads → fetchStackFrames → fetchRegisters → disassemble
    Store->>Core: DiffEngine.changedRegisters, BranchAnalyzer.analyze, SourceFileCache.lines
    Core-->>Store: changedRegisterNames, branchArrows, activeSourceLines
    Store-->>UI: Instant repaint (Source, Disasm + Arrows, Registers)

    Store->>Backend: Tier 2: fetchLocals → listBreakpoints → fetchMemoryRegions (if empty) → readMemory(SP & Hex)
    Store->>Core: DiffEngine.changedVariables, DiffEngine.changedMemoryOffsets
    Core-->>Store: changedVariableNames, changedHexOffsets
    Store-->>UI: Update Locals, Breakpoints, Stack, Hex Dump
```

---

## 3. Module Boundaries & Key Files

| SwiftPM Target | Dependencies | Role & Key Components |
| :--- | :--- | :--- |
| **GDBUIApp** | `DebuggerCore`, `DebuggerUI`, `BackendMock`, `BackendGDBMI3` | Composition root ([`GDBUIApp.swift`](../Sources/GDBUIApp/GDBUIApp.swift)). Wires `BackendRegistry`, creates `DebugStore`, mounts `MainWindowView` and `DebuggerCommands` (menus/shortcuts). Packaged into `.app` via [`package_app.sh`](../scripts/package_app.sh). |
| **DebuggerCore** | *None (Foundation only)* | Shared contract & pure logic: [`DebuggerBackend.swift`](../Sources/DebuggerCore/Protocol/DebuggerBackend.swift) (`DebuggerBackend`, `BackendCapabilities`, `DebugEvent`, `BackendRegistry`), engines ([`BranchAnalyzer.swift`](../Sources/DebuggerCore/Engine/BranchAnalyzer.swift), [`DiffEngine.swift`](../Sources/DebuggerCore/Engine/DiffEngine.swift), [`SourceFileCache.swift`](../Sources/DebuggerCore/Engine/SourceFileCache.swift)), and models ([`Address.swift`](../Sources/DebuggerCore/Models/Address.swift), [`DisassemblyModels.swift`](../Sources/DebuggerCore/Models/DisassemblyModels.swift), [`RegisterModels.swift`](../Sources/DebuggerCore/Models/RegisterModels.swift), [`RuntimeModels.swift`](../Sources/DebuggerCore/Models/RuntimeModels.swift), [`TargetConfig.swift`](../Sources/DebuggerCore/Models/TargetConfig.swift)). |
| **DebuggerUI** | `DebuggerCore` | Frontend with zero backend-specific imports: session core ([`DebugStore.swift`](../Sources/DebuggerUI/State/DebugStore.swift)) with per-domain feature stores ([`State/Features/`](../Sources/DebuggerUI/State/Features)), window shell & connection UI ([`MainWindowView.swift`](../Sources/DebuggerUI/Shell/MainWindowView.swift), [`Connection/`](../Sources/DebuggerUI/Shell/Connection), plus [`Toolbar/`](../Sources/DebuggerUI/Shell/Toolbar), [`Menus/`](../Sources/DebuggerUI/Shell/Menus), [`Workspace/`](../Sources/DebuggerUI/Shell/Workspace) and [`CommandPalette/`](../Sources/DebuggerUI/Shell/CommandPalette)), pane chrome around the canvases ([`Panes/`](../Sources/DebuggerUI/Panes): Source, Disassembly, Hex headers), inspector panels ([`Panels/`](../Sources/DebuggerUI/Panels): one folder per panel with a pure view, presentation model and store container), and virtualized AppKit canvases ([`SourceCanvasView.swift`](../Sources/DebuggerUI/Canvases/Source/SourceCanvasView.swift), [`DisassemblyCanvasView.swift`](../Sources/DebuggerUI/Canvases/Disassembly/DisassemblyCanvasView.swift), [`HexGridView.swift`](../Sources/DebuggerUI/Canvases/Hex/HexGridView.swift)). |
| **BackendGDBMI3** | `DebuggerCore` | Real GDB/MI3 driver ([`GDBMI3Backend.swift`](../Sources/BackendGDBMI3/GDBMI3Backend.swift)) over a FIFO serialized subprocess/SSH transport ([`MI3Transport.swift`](../Sources/BackendGDBMI3/MI3Transport.swift)) and recursive-descent MI3 parser ([`MI3Parser.swift`](../Sources/BackendGDBMI3/MI3Parser.swift), [`MI3Record.swift`](../Sources/BackendGDBMI3/MI3Record.swift)). |
| **BackendMock** | `DebuggerCore` | Deterministic in-memory debugger ([`MockBackend.swift`](../Sources/BackendMock/MockBackend.swift)) backed by AArch64 & x86-64 kernel fixtures ([`MockKernelFixtures.swift`](../Sources/BackendMock/MockKernelFixtures.swift)) for offline UI development and testing. |
| **Test Suites** | Respective targets | Headless unit tests in [`DebuggerCoreTests.swift`](../Tests/DebuggerCoreTests/DebuggerCoreTests.swift), [`BackendGDBMI3Tests.swift`](../Tests/BackendGDBMI3Tests/BackendGDBMI3Tests.swift), and [`BackendMockTests.swift`](../Tests/BackendMockTests/BackendMockTests.swift). |

---

## 4. Key Architectural Properties

- **Strict Dependency Inversion:** `DebuggerUI`, `BackendGDBMI3`, and `BackendMock` depend exclusively on `DebuggerCore` (defined in [`Package.swift`](../Package.swift)). Only `GDBUIApp` imports all modules to wire them together at launch.
- **Actor Isolation & Thread Safety:** Backends (`GDBMI3Backend`, `MockBackend`), `MI3Transport`, and `SourceFileCache` are Swift `actor`s; UI state is isolated on `@MainActor` in `DebugStore` and its feature stores; asynchronous events flow upward via `AsyncStream<DebugEvent>`.
- **Hybrid SwiftUI + AppKit Rendering:** SwiftUI drives layout, toolbars, modals, and inspector panels, while custom AppKit `NSView` canvases inside `NSScrollView` handle virtualized scrolling and CoreGraphics/CoreText drawing (source gutter, Bezier jump arrows, hex grid).
