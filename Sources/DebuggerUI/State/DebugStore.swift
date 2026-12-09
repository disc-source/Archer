import Foundation
import os
import Observation
import DebuggerCore

/// Central @Observable @MainActor session driving the SwiftUI shell and AppKit canvases.
///
/// One store serves one debug session: the host builds it with the config to connect with and
/// drops it when `onClose` reports that the session ended.
///
/// Owns the backend connection, execution control, navigation, and the tiered refresh that
/// keeps visible views in sync. Feature state and feature-local actions live in the feature
/// stores below; anything that spans several features is coordinated here.
@Observable
@MainActor
public final class DebugStore {
    public let registry: BackendRegistry

    // MARK: - Feature stores
    public let console: ConsoleStore
    public let breakpoints: BreakpointsStore
    public let registers: RegistersStore
    public let variables: VariablesStore
    public let disassembly: DisassemblyStore
    public let memory: MemoryStore
    public let source: SourceStore
    public let symbols: SymbolsStore

    // MARK: - Session
    private(set) var backend: (any DebuggerBackend)?
    private var eventPumpTask: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    /// Bumped by every connect and disconnect; a connect that has been superseded stops applying results.
    private var connectGeneration = 0

    public private(set) var status: SessionStatus = .disconnected
    /// The config of the current (or last) connect; a restart after the target exits reuses it.
    public private(set) var config: TargetConnectionConfig
    /// Called once when a live session ends: a disconnect, or the backend going away.
    /// Not called by `stop()`, which keeps the session open for a restart.
    /// Not called when a connect fails; the status then holds the error.
    public var onClose: (() -> Void)?
    public private(set) var sessionInfo: SessionInfo?
    public private(set) var capabilities: BackendCapabilities = []
    /// The session's debugger ("GDB", "LLDB"), naming its console tab; nil with no backend.
    public var debuggerName: String? { backend?.debuggerName }
    public private(set) var architecture: TargetArchitecture = .aarch64

    // MARK: - Execution context
    public private(set) var activePC: Address?
    public private(set) var stackFrames: [StackFrame] = []
    public private(set) var selectedFrameIndex: Int = 0
    public private(set) var threads: [ThreadInfo] = []
    public private(set) var currentThreadID: String?
    public private(set) var navigationHistory = NavigationHistory()
    /// Whether the last resume Archer asked for was a step, so its stop stays out of the history.
    @ObservationIgnored private var lastResumeWasStep = false

    // MARK: - Workspace
    /// The perspectives on offer; the toolbar and View menu list them in this order.
    public let perspectives: PerspectiveRegistry
    /// The perspective showing and each tab group's selected tab.
    public private(set) var workspace: WorkspaceSelection {
        didSet {
            guard workspace != oldValue, status.isPaused else { return }
            Task { await loadMissingForCurrentView() }
        }
    }

    // Views loaded lazily: data is fetched only while visible and marked stale otherwise.
    private var registersStale = true
    private var disassemblyStale = true
    private var hexStale = true
    private var stackStale = true
    private var memoryMapStale = true

    /// Data needed by the components on screen.
    private var visibleNeeds: Set<WorkspaceData> {
        perspectives.visibleComponents(workspace, capabilities: capabilities).reduce(into: []) { $0.formUnion($1.dataNeeds) }
    }
    private var needsDisassembly: Bool { visibleNeeds.contains(.disassembly) }
    private var needsRegisters: Bool { visibleNeeds.contains(.registers) }
    private var needsHex: Bool { visibleNeeds.contains(.hex) }
    private var needsStack: Bool { visibleNeeds.contains(.stack) }
    /// Which value inspector sources are re-read on every stop (their panels are on screen).
    var inspectorSourcesKeptCurrent: ValueInspectorSources {
        ValueInspectorSources(registers: needsRegisters, hex: needsHex, stack: needsStack)
    }
    private var needsMemoryMap: Bool { visibleNeeds.contains(.memoryMap) }
    private var needsSymbols: Bool { visibleNeeds.contains(.symbols) }

    // MARK: - Activity indicator
    private var activeLoadOps: [(id: UUID, label: String)] = []
    public var isLoadingContent: Bool { !activeLoadOps.isEmpty }
    public var activeLoadingLabel: String? { activeLoadOps.last?.label }
    public private(set) var showLoadCompleteFlash: Bool = false
    public private(set) var wireTxActive: Bool = false
    public private(set) var wireRxActive: Bool = false
    private var loadCompleteTask: Task<Void, Never>?

    public init(
        registry: BackendRegistry,
        config: TargetConnectionConfig = TargetConnectionConfig(),
        perspectives: PerspectiveRegistry = .standard,
        defaults: UserDefaults = .standard
    ) {
        self.registry = registry
        self.config = config
        self.perspectives = perspectives
        workspace = perspectives.initialSelection
        console = ConsoleStore(wireFormatters: { registry.wireLogFormatters() })
        breakpoints = BreakpointsStore()
        registers = RegistersStore()
        variables = VariablesStore()
        disassembly = DisassemblyStore(defaults: defaults)
        memory = MemoryStore()
        source = SourceStore()
        symbols = SymbolsStore()

        console.session = self
        breakpoints.session = self
        registers.session = self
        variables.session = self
        disassembly.session = self
        memory.session = self
        source.session = self
    }

    // MARK: - Session Lifecycle

    public func connect(config: TargetConnectionConfig) async {
        connectGeneration += 1
        let generation = connectGeneration
        await tearDownSession(killTarget: false)
        guard generation == connectGeneration else { return }
        self.config = config
        status = .connecting

        // Reset all stale state from any prior session
        await source.reset(for: config)
        guard generation == connectGeneration else { return }
        activePC = nil
        navigationHistory = NavigationHistory()
        stackFrames = []
        selectedFrameIndex = 0
        threads = []
        currentThreadID = nil
        // The backend applies the configured syntax at connect; the header must show the same.
        disassembly.reset(syntax: config.disassemblySyntax)
        registers.reset()
        variables.reset()
        memory.reset()
        symbols.reset()
        breakpoints.items = []

        guard let newBackend = registry.makeBackend(id: config.backendID) else {
            status = .error("Unknown backend: \(config.backendID)")
            return
        }

        backend = newBackend
        capabilities = newBackend.capabilities
        startEventPump(for: newBackend)

        do {
            let info = try await newBackend.connect(config: config)
            guard generation == connectGeneration else {
                // A newer connect or a disconnect took over while this one was in flight.
                if newBackend !== backend { try? await newBackend.disconnect(killTarget: false) }
                return
            }
            sessionInfo = info
            architecture = info.architecture
            if let pc = info.initialPC {
                activePC = pc
                navigationHistory.push(pc)
            }
            if !status.isConnected {
                status = .paused(StopInfo(reason: .paused, address: info.initialPC))
            }
            await refreshAll(forceFull: true)
        } catch {
            try? await newBackend.disconnect(killTarget: false)
            guard generation == connectGeneration else { return }
            eventPumpTask?.cancel()
            backend = nil
            status = .error(error.localizedDescription)
            report("Connection failed: \(error.localizedDescription)")
        }
    }

    public func disconnect(killTarget: Bool = false) async {
        connectGeneration += 1
        await tearDownSession(killTarget: killTarget)
        sessionClosed()
    }

    /// Ends the debugged target but keeps the session open, showing the "Exited" state so
    /// Continue becomes Restart (a reconnect with the same config).
    ///
    /// A local target is killed. A remote target (e.g. a QEMU gdbstub) is detached instead:
    /// killing it would end the stub, and Restart could not reconnect.
    /// While still connecting there is nothing to keep, so this falls back to `disconnect`.
    public func stop() async {
        guard status.isConnected else {
            if status == .connecting { await disconnect(killTarget: true) }
            return
        }
        guard !status.isExited else { return }
        connectGeneration += 1
        let info = sessionInfo
        let keptCapabilities = capabilities
        let killTarget = !(info?.isRemote ?? false)
        await tearDownSession(killTarget: killTarget)
        // Keep the title and capabilities so the workspace keeps its panes and badge.
        sessionInfo = info
        capabilities = keptCapabilities
        status = .paused(StopInfo(reason: .exited, address: activePC))
        report(killTarget ? "Target terminated." : "Detached from remote target.", level: .default)
    }

    private func sessionClosed() {
        let onClose = onClose
        self.onClose = nil
        onClose?()
    }

    /// Stops all session work and disconnects the current backend.
    private func tearDownSession(killTarget: Bool) async {
        refreshTask?.cancel()
        disassembly.cancelLoads()
        memory.cancelLoads()
        eventPumpTask?.cancel()
        loadCompleteTask?.cancel()
        activeLoadOps.removeAll()
        showLoadCompleteFlash = false
        wireTxActive = false
        wireRxActive = false
        if let backend {
            try? await backend.disconnect(killTarget: killTarget)
        }
        backend = nil
        sessionInfo = nil
        capabilities = []
        status = .disconnected
    }

    // MARK: - Execution

    /// Continues, or reconnects with the last config once the target has exited.
    public func continueExecution() {
        if status.isExited {
            Task { await self.connect(config: self.config) }
            return
        }
        lastResumeWasStep = false
        runBackendAction { try await $0.continueExecution() }
    }

    public func interrupt() {
        runBackendAction { try await $0.interrupt() }
    }

    public func stepOver(granularity: StepGranularity = .sourceLine) {
        lastResumeWasStep = true
        runBackendAction { try await $0.stepOver(granularity: granularity) }
    }

    public func stepInto(granularity: StepGranularity = .sourceLine) {
        lastResumeWasStep = true
        runBackendAction { try await $0.stepInto(granularity: granularity) }
    }

    public func stepOut() {
        lastResumeWasStep = true
        runBackendAction { try await $0.stepOut() }
    }

    public func runToAddress(_ address: Address) {
        lastResumeWasStep = false
        runBackendAction { try await $0.runToAddress(address) }
    }

    public func setProgramCounter(_ address: Address) {
        runBackendAction {
            try await $0.setProgramCounter(address)
            await self.refreshAll(forceFull: false)
        }
    }

    public func setArchitecture(_ arch: TargetArchitecture) {
        architecture = arch
        runBackendAction {
            try await $0.setArchitecture(arch)
            await self.refreshAll(forceFull: true)
        }
    }

    public func loadSymbols(path: String, textOffset: Address?) {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        runBackendAction { backend in
            try await backend.loadSymbols(path: trimmed, textOffset: textOffset)
            await self.refreshAll(forceFull: true)
        }
    }

    // MARK: - Frames & Threads

    public func selectFrame(_ frame: StackFrame) {
        selectedFrameIndex = frame.level
        disassembly.selectedAddress = frame.address
        if let loc = frame.location {
            source.highlight(line: loc.line)
            Task { await source.load(location: loc) }
        }
        Task {
            registersStale = true
            if needsDisassembly {
                await disassembly.refresh(around: frame.address)
                disassemblyStale = false
            } else {
                disassemblyStale = true
            }
            if let backend {
                do {
                    try await variables.reloadLocals(using: backend, threadID: currentThreadID, frameIndex: frame.level, trackChanges: false)
                } catch {
                    report("Locals error: \(error.localizedDescription)")
                }
            }
        }
    }

    public func selectThread(_ thread: ThreadInfo) {
        currentThreadID = thread.id
        runBackendAction { backend in
            try await backend.selectThread(id: thread.id)
            await self.refreshAll(forceFull: true)
        }
    }

    // MARK: - Navigation & Cross-View Sync

    public func followInDisassembly(_ address: Address, recordHistory: Bool = true) {
        if recordHistory { navigationHistory.recordJump(from: disassembly.focusAddress, to: address) }
        disassembly.selectedAddress = address
        reveal(.disassembly)
        // Inside a listed section: just select it, keeping the section.
        if let section = disassembly.section, section.contains(address),
           DisassemblyItemQueries.instruction(at: address, in: disassembly.items) != nil {
            return
        }
        disassembly.requestRefresh(around: address)
    }

    /// Lists the whole of `section` (e.g. a `.text` region) in the disassembly pane, from its start.
    public func showDisassembly(of section: DisassemblySection) {
        navigationHistory.recordJump(from: disassembly.focusAddress, to: section.start)
        disassembly.selectedAddress = section.start
        // Loaded here; the perspective switch below must not replace it with a window around the focus.
        disassemblyStale = false
        disassembly.requestSection(section)
        reveal(.disassembly)
    }

    /// Shows `count` bytes (default: `MemoryStore.defaultHexByteCount`) at `address` in the hex dump
    /// and brings the Hex tab forward.
    public func followInHex(_ address: Address, space: MemorySpace? = nil, count: Int? = nil) {
        memory.showHex(at: address, space: space, count: count)
        reveal(.hex)
        memory.requestHexRefresh()
    }

    // MARK: - Symbols

    /// Lists the whole symbol when its size is known, else disassembles around its start.
    public func showDisassembly(ofSymbol name: String, start: Address, size: UInt64?) {
        if let size, size > 0, case let (end, overflow) = start.rawValue.addingReportingOverflow(size), !overflow {
            showDisassembly(of: DisassemblySection(name: name, start: start, end: Address(end)))
        } else {
            followInDisassembly(start)
        }
    }

    /// Opens `path` in the source pane at `line` and brings the pane forward.
    public func showSource(path: String, line: Int?) {
        source.open(path: path, line: line)
        reveal(.source)
    }

    /// Refetches the symbol table, now if the Symbols panel is visible, else when it next shows.
    public func reloadSymbolTable() {
        symbols.invalidate()
        guard status.isPaused else { return }
        Task { await loadMissingForCurrentView() }
    }

    private func loadSymbolTable(using backend: any DebuggerBackend) async {
        do {
            try await symbols.reload(using: backend)
        } catch {
            report("Symbols error: \(error.localizedDescription)")
        }
    }

    // MARK: - Workspace

    public var currentPerspective: PerspectiveDescriptor? {
        perspectives.descriptor(id: workspace.perspectiveID)
    }

    /// Shows the perspective `id`; an id that isn't registered is ignored.
    public func selectPerspective(_ id: String) {
        guard perspectives.all.contains(where: { $0.id == id }) else { return }
        workspace.perspectiveID = id
    }

    public func selectTab(_ component: WorkspaceComponent, inGroup groupID: String) {
        workspace.activeTabs[groupID] = component
    }

    /// Brings `component` on screen: selects its tab, or switches to a perspective that has it.
    public func reveal(_ component: WorkspaceComponent) {
        workspace = perspectives.revealing(component, from: workspace)
    }

    public func navigateBack() {
        if let addr = navigationHistory.goBack() {
            followInDisassembly(addr, recordHistory: false)
        }
    }

    public func navigateForward() {
        if let addr = navigationHistory.goForward() {
            followInDisassembly(addr, recordHistory: false)
        }
    }

    /// Selects the instruction at `address` and highlights its source line, loading the
    /// instruction's source file into the source pane when it isn't the one showing.
    public func selectDisassemblyInstruction(at address: Address) {
        disassembly.selectedAddress = address
        guard let ins = DisassemblyItemQueries.instruction(at: address, in: disassembly.items),
              let line = ins.sourceLine else { return }
        source.highlight(line: line)
        // Loading the file doesn't touch the highlight, so the line set above carries over.
        if let file = ins.sourceFile, !Self.isShowing(file, activeFile: source.activeFile) {
            Task { await source.load(location: SourceLocation(file: file, fullPath: file, line: line)) }
        }
    }

    /// Whether the source pane's `activeFile` is the file an instruction names as `file`.
    nonisolated static func isShowing(_ file: String, activeFile: String?) -> Bool {
        guard let activeFile else { return false }
        return activeFile == file || SourceLocation(file: file, line: 1).matches(filePath: activeFile)
    }

    /// Highlights a source line and selects its first instruction, loading disassembly for the
    /// file when the line isn't in the current listing.
    public func selectSourceLine(_ line: Int) {
        source.highlight(line: line)
        if let ins = DisassemblyItemQueries.instruction(forSourceLine: line, file: source.activeFile, in: disassembly.items) {
            disassembly.selectedAddress = ins.address
        } else if let activeFile = source.activeFile {
            Task { await syncWorkspaceToSourceFile(path: activeFile, line: line) }
        }
    }

    /// Loads disassembly (plus branch/call context) for the given source file without disturbing the Hex Dump.
    public func syncWorkspaceToSourceFile(path: String, line: Int? = nil) async {
        guard backend != nil, status.isConnected else { return }
        guard needsDisassembly else {
            disassemblyStale = true
            return
        }

        if path == source.pcFile, let pc = activePC, line == nil || line == source.activeLine {
            disassembly.selectedAddress = pc
            await disassembly.refresh(around: pc)
            return
        }
        await disassembly.showSourceFile(path: path, line: line)
    }

    // MARK: - Coalesced Tiered Refresh

    /// Re-syncs with the target. Tier 1 (threads, frames, registers, PC, disassembly, source)
    /// paints first; tier 2 (locals, watches, breakpoints, and memory views when visible) follows.
    /// A newer refresh cancels an older one.
    public func refreshAll(forceFull: Bool) async {
        await startRefresh(forceFull: forceFull)?.value
    }

    /// Starts a refresh without waiting for it, cancelling the one in flight.
    @discardableResult
    private func startRefresh(forceFull: Bool) -> Task<Void, Never>? {
        refreshTask?.cancel()
        guard let backend else { return nil }

        let task = Task { [weak self] in
            guard let self else { return }
            let loadToken = self.beginLoading("Syncing…")
            defer { self.endLoading(loadToken) }

            self.registersStale = true
            self.disassemblyStale = true
            self.hexStale = true
            self.stackStale = true
            if forceFull { self.memoryMapStale = true }

            // Tier 1: Threads + Stack (+ Registers only when visible or needed for Stack)
            do {
                let newThreads = try await backend.fetchThreads()
                guard !Task.isCancelled else { return }
                self.threads = newThreads
                if let active = newThreads.first(where: { $0.isCurrent }) ?? newThreads.first {
                    self.currentThreadID = active.id
                }
            } catch {
                self.report("Threads error: \(error.localizedDescription)")
            }

            do {
                let newFrames = try await backend.fetchStackFrames(threadID: self.currentThreadID, range: 0..<32)
                guard !Task.isCancelled else { return }
                self.stackFrames = newFrames
                if let arch = newFrames.first?.architecture, arch != .unknown {
                    self.architecture = arch
                }
            } catch {
                self.report("Stack frames error: \(error.localizedDescription)")
            }

            if self.needsRegisters {
                do {
                    try await self.registers.reload(using: backend, threadID: self.currentThreadID, frameIndex: self.selectedFrameIndex)
                    guard !Task.isCancelled else { return }
                    self.registersStale = false
                } catch {
                    self.report("Registers error: \(error.localizedDescription)")
                }
            }

            let registerPC = self.registersStale ? nil : self.registers.value(named: self.architecture.programCounterRegister).map(Address.init)
            if let resolvedPC = registerPC ?? self.stackFrames.first?.address ?? self.activePC {
                self.activePC = resolvedPC
                self.disassembly.selectedAddress = resolvedPC
            }

            var stopLocation: SourceLocation? = nil
            if case .paused(let stop) = self.status {
                stopLocation = stop.location
            }
            let primarySourceLoc = self.stackFrames.first?.location ?? stopLocation

            // Only fetch disassembly if visible OR as a fallback when Frame/Stop lacked source location
            if self.needsDisassembly || primarySourceLoc == nil {
                await self.disassembly.refresh(around: self.activePC)
                self.disassemblyStale = false
                guard !Task.isCancelled else { return }
            }

            let disasmLoc = primarySourceLoc == nil
                ? self.activePC.flatMap { DisassemblyItemQueries.sourceLocation(ofInstructionAt: $0, in: self.disassembly.items) }
                : nil
            if let loc = primarySourceLoc ?? disasmLoc {
                self.source.setPCLine(loc.line)
                await self.source.load(location: loc, isActivePC: true)
            } else if self.activePC != nil {
                // The selected frame's line if it has one (a refresh must not undo a frame selection),
                // else the innermost caller with source.
                await self.source.showStopWithoutSource(
                    nearest: self.selectedFrameLocation ?? self.stackFrames.lazy.compactMap(\.location).first)
            }

            if forceFull || self.source.availableFiles.isEmpty {
                await self.source.refreshAvailableFiles()
            }

            guard !Task.isCancelled else { return }

            // Tier 2: Locals, Watches, Breakpoints (+ Memory Map, Stack, Hex only when visible)
            do {
                try await self.variables.reloadLocals(using: backend, threadID: self.currentThreadID, frameIndex: self.selectedFrameIndex, trackChanges: true)
                guard !Task.isCancelled else { return }
            } catch {
                self.report("Locals error: \(error.localizedDescription)")
            }

            await self.variables.refreshWatches(using: backend, frameIndex: self.selectedFrameIndex)
            guard !Task.isCancelled else { return }

            do {
                let newBps = try await backend.listBreakpoints()
                guard !Task.isCancelled else { return }
                self.breakpoints.items = newBps
            } catch {
                self.report("Breakpoints error: \(error.localizedDescription)")
            }

            if self.needsMemoryMap && (forceFull || self.memory.regions.isEmpty || self.memoryMapStale) {
                do {
                    try await self.memory.reloadRegions(using: backend)
                    if !Task.isCancelled { self.memoryMapStale = false }
                } catch {
                    self.report("Memory map error: \(error.localizedDescription)")
                }
            }

            if self.needsSymbols && self.symbols.isStale {
                await self.loadSymbolTable(using: backend)
            }

            if self.needsStack {
                await self.memory.refreshStack()
                self.stackStale = false
            }

            if self.needsHex {
                self.memory.anchorHexIfNeeded()
                await self.memory.refreshHex()
                self.hexStale = false
            }
        }
        refreshTask = task
        return task
    }

    /// On-demand loader triggered when switching from Source-only mode to Hybrid/Low-Level
    /// or opening a previously hidden bottom drawer tab (Hex, Stack, Memory Map).
    public func loadMissingForCurrentView() async {
        // Let a refresh in flight finish first; it may already load what this view needs.
        await refreshTask?.value
        guard let backend, status.isPaused else { return }
        let loadRegs = needsRegisters && registersStale
        let loadDisasm = needsDisassembly && disassemblyStale
        let loadMemMap = needsMemoryMap && (memoryMapStale || memory.regions.isEmpty)
        let loadStack = needsStack && stackStale
        let loadHex = needsHex && hexStale
        let loadSymbols = needsSymbols && symbols.isStale
        guard loadRegs || loadDisasm || loadMemMap || loadStack || loadHex || loadSymbols else { return }

        let loadToken = beginLoading("Loading view…")
        defer { endLoading(loadToken) }

        if loadRegs {
            do {
                try await registers.reload(using: backend, threadID: currentThreadID, frameIndex: selectedFrameIndex)
                registersStale = false
            } catch {
                report("Registers error: \(error.localizedDescription)")
            }
        }

        if loadDisasm {
            await disassembly.refresh(around: disassembly.focusAddress)
            disassemblyStale = false
        }

        if loadMemMap {
            do {
                try await memory.reloadRegions(using: backend)
                memoryMapStale = false
            } catch {
                report("Memory map error: \(error.localizedDescription)")
            }
        }

        if loadSymbols {
            await loadSymbolTable(using: backend)
        }

        if loadStack {
            await memory.refreshStack()
            stackStale = false
        }

        if loadHex {
            memory.anchorHexIfNeeded()
            await memory.refreshHex()
            hexStale = false
        }
    }

    // MARK: - Event Pump

    private func startEventPump(for backend: any DebuggerBackend) {
        eventPumpTask?.cancel()
        eventPumpTask = Task { [weak self] in
            for await event in backend.events {
                // A torn-down session must not see its backend's last events (e.g. `.disconnected`
                // after a Stop, which would close the window).
                guard let self, !Task.isCancelled else { break }
                self.handleEvent(event)
            }
        }
    }

    private func handleEvent(_ event: DebugEvent) {
        switch event {
        case .connected(let info):
            sessionInfo = info
            architecture = info.architecture
        case .running:
            // Guard against a late `.running` arriving after a fast-exiting target already emitted `.exited`.
            guard !status.isExited else { return }
            refreshTask?.cancel()
            status = .running
        case .stopped(let stop):
            status = .paused(stop)
            if stop.reason == .exited {
                refreshTask?.cancel()
                return
            }
            if let tid = stop.threadID {
                currentThreadID = tid
            }
            if let pc = stop.address {
                activePC = pc
                if NavigationHistory.records(stop.reason, followsStep: lastResumeWasStep) {
                    navigationHistory.push(pc)
                }
            }
            lastResumeWasStep = false
            selectedFrameIndex = 0
            // Don't wait for the refresh, so exit/disconnect events are handled immediately.
            startRefresh(forceFull: memory.regions.isEmpty)
        case .threadsChanged(let list):
            threads = list
        case .breakpointsChanged(let list):
            breakpoints.items = list
        case .consoleOutput(let stream, let text):
            console.append(stream, text)
        case .disconnected(let reason):
            refreshTask?.cancel()
            status = .disconnected
            if let reason { report(reason, level: .default) }
            sessionClosed()
        case .error(let msg):
            report("Error: \(msg)")
        case .symbolsLoaded(let mod):
            report("Loaded symbols: \(mod.name)", level: .default)
            reloadSymbolTable()
        }
    }
}

// MARK: - DebugSession

extension DebugStore: DebugSession {
    var registerValues: [RegisterValue] { registers.values }
    var topFrameLocation: SourceLocation? { stackFrames.first?.location }
    /// Source location of the selected frame, the one the locals belong to.
    public var selectedFrameLocation: SourceLocation? {
        stackFrames.first { $0.level == selectedFrameIndex }?.location
    }
    var referencedSourcePaths: [String] {
        stackFrames.compactMap { $0.location?.fullPath } + breakpoints.items.compactMap { $0.location?.fullPath }
    }

    func beginLoading(_ label: String) -> UUID {
        let token = UUID()
        loadCompleteTask?.cancel()
        showLoadCompleteFlash = false
        activeLoadOps.append((token, label))
        return token
    }

    /// Ends a load; when nothing else is loading, flashes "Loaded" for 1.2 s.
    func endLoading(_ token: UUID) {
        activeLoadOps.removeAll { $0.id == token }
        if activeLoadOps.isEmpty {
            showLoadCompleteFlash = true
            loadCompleteTask?.cancel()
            loadCompleteTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                guard !Task.isCancelled else { return }
                self?.showLoadCompleteFlash = false
            }
        }
    }

    /// Records one of Archer's own messages in the unified log (`ArcherLog.session`). The console
    /// tabs carry only the debugger's and the program's output; failures the user must see will
    /// get dialogs.
    func report(_ message: String) {
        report(message, level: .error)
    }

    /// `level` `.default` is notice.
    private func report(_ message: String, level: OSLogType) {
        ArcherLog.session.log(level: level, "\(message, privacy: .public)")
    }

    func runBackendAction(_ operation: @escaping @MainActor (any DebuggerBackend) async throws -> Void) {
        guard let backend else { return }
        Task {
            let loadToken = self.beginLoading("Requesting…")
            defer { self.endLoading(loadToken) }
            do {
                try await operation(backend)
            } catch {
                self.report("Error: \(error.localizedDescription)")
            }
        }
    }
}
