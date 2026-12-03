import Foundation
import Observation
import DebuggerCore

public enum SessionStatus: Equatable, Sendable {
    case disconnected
    case connecting
    case running
    case paused(StopInfo)
    case error(String)

    public var label: String {
        switch self {
        case .disconnected: return "Disconnected"
        case .connecting: return "Connecting…"
        case .running: return "Running"
        case .paused(let stop): return stop.reason.rawValue
        case .error: return "Error"
        }
    }

    public var isPaused: Bool {
        if case .paused = self { return true }
        return false
    }

    public var isConnected: Bool {
        switch self {
        case .running, .paused: return true
        default: return false
        }
    }
}

public enum WorkspacePerspective: Int, CaseIterable, Identifiable, Sendable {
    case sourceFirst = 1
    case hybrid = 2
    case reversing = 3

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .sourceFirst: return "Source"
        case .hybrid: return "Hybrid"
        case .reversing: return "Low-Level"
        }
    }

    public var shortcutHint: String { "⌘\(rawValue)" }
}

public enum BottomDrawerTab: String, CaseIterable, Identifiable, Sendable {
    case hex = "Hex Dump"
    case stack = "Stack"
    case console = "Console"
    case breakpoints = "Breakpoints"
    case memoryMap = "Memory Map"

    public var id: String { rawValue }
}

public struct ConsoleLine: Identifiable, Sendable {
    public let id = UUID()
    public let stream: ConsoleStream
    public let text: String
}

/// Central @Observable @MainActor state container driving the SwiftUI shell and AppKit canvases.
@Observable
@MainActor
public final class DebugStore {
    public let registry: BackendRegistry
    private var backend: (any DebuggerBackend)?
    private var eventPumpTask: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    private let sourceCache = SourceFileCache()

    // MARK: - Session & Configuration
    public var status: SessionStatus = .disconnected
    public var sessionInfo: SessionInfo?
    public var capabilities: BackendCapabilities = []
    public var architecture: TargetArchitecture = .aarch64
    public var disassemblyMode: DisassemblyMode = .assemblyOnly
    public var disassemblySyntax: DisassemblySyntax = .intel
    public var showOpcodes: Bool = true
    public var connectionConfig: TargetConnectionConfig = TargetConnectionConfig()

    // MARK: - Workspace & Navigation State
    public var perspective: WorkspacePerspective = .hybrid
    public var activeBottomTab: BottomDrawerTab = .hex
    public var isConnectionSheetPresented: Bool = false
    public var isCommandPalettePresented: Bool = false

    public var activePC: Address?
    public var activeSourceFile: String?
    public var activeSourceLines: [String] = []
    public var activeSourceLine: Int?
    public var highlightedSourceLine: Int?
    public var selectedDisasmAddress: Address?
    public var highlightedToken: String?
    public var navigationHistory = NavigationHistory()

    // MARK: - Inspection Snapshots & Diffs
    public var registers: [RegisterValue] = []
    public var changedRegisterNames: Set<String> = []
    public var disassemblyItems: [DisassemblyItem] = []
    public var branchArrows: [BranchArrow] = []
    public var stackFrames: [StackFrame] = []
    public var selectedFrameIndex: Int = 0
    public var threads: [ThreadInfo] = []
    public var breakpoints: [Breakpoint] = []
    public var locals: [VariableNode] = []
    public var watches: [VariableNode] = []
    public var changedVariableNames: Set<String> = []
    public var memoryRegions: [MemoryRegion] = []

    // MARK: - Memory & Stack Snapshots
    public var hexBaseAddress: Address = Address(0xffff800000208000)
    public var hexLockExpression: String = ""
    public var hexMemorySpace: MemorySpace = .virtual
    public var hexChunk: MemoryChunk?
    public var changedHexOffsets: Set<Int> = []
    public var selectedInspectorBytes: Data = Data()
    public var selectedInspectorLabel: String = ""

    public var stackChunk: MemoryChunk?
    public var stackPointerAddress: Address?

    // MARK: - Console
    public var consoleLines: [ConsoleLine] = []

    // MARK: - Connection Test State
    public var isTestingConnection: Bool = false
    public var lastTestResult: ConnectionTestResult?

    private static let savedConfigKey = "dev.sahayaraj.gdb-ui.lastConnectionConfig"

    public init(registry: BackendRegistry) {
        self.registry = registry
        if let data = UserDefaults.standard.data(forKey: Self.savedConfigKey),
           let decoded = try? JSONDecoder().decode(TargetConnectionConfig.self, from: data) {
            self.connectionConfig = decoded
        }
    }

    public func saveConnectionConfig(_ config: TargetConnectionConfig) {
        connectionConfig = config
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: Self.savedConfigKey)
        }
    }

    // MARK: - Session Lifecycle

    public func testConnection(config: TargetConnectionConfig) async {
        saveConnectionConfig(config)
        isTestingConnection = true
        lastTestResult = nil
        defer { isTestingConnection = false }

        guard let probeBackend = registry.makeBackend(id: config.backendID) else {
            lastTestResult = ConnectionTestResult(
                success: false,
                summary: "Unknown backend '\(config.backendID)'",
                checks: []
            )
            return
        }

        let result = await probeBackend.testConnection(config: config)
        lastTestResult = result
    }

    public func connect(config: TargetConnectionConfig) async {
        await disconnect(killTarget: false)
        saveConnectionConfig(config)
        lastTestResult = nil
        status = .connecting

        guard let newBackend = registry.makeBackend(id: config.backendID) else {
            status = .error("Unknown backend: \(config.backendID)")
            return
        }

        backend = newBackend
        capabilities = newBackend.capabilities
        startEventPump(for: newBackend)

        do {
            let info = try await newBackend.connect(config: config)
            sessionInfo = info
            architecture = info.architecture
            if let pc = info.initialPC {
                activePC = pc
                navigationHistory.push(pc)
            }
            await refreshAll(forceFull: true)
        } catch {
            try? await newBackend.disconnect(killTarget: false)
            backend = nil
            status = .error(error.localizedDescription)
            appendConsole(.log, "Connection failed: \(error.localizedDescription)\n")
        }
    }

    public func disconnect(killTarget: Bool = false) async {
        refreshTask?.cancel()
        eventPumpTask?.cancel()
        if let backend {
            try? await backend.disconnect(killTarget: killTarget)
        }
        backend = nil
        sessionInfo = nil
        capabilities = []
        status = .disconnected
    }

    // MARK: - Execution Actions

    public func continueExecution() {
        runBackendAction { try await $0.continueExecution() }
    }

    public func interrupt() {
        runBackendAction { try await $0.interrupt() }
    }

    public func stepOver(granularity: StepGranularity = .sourceLine) {
        runBackendAction { try await $0.stepOver(granularity: granularity) }
    }

    public func stepInto(granularity: StepGranularity = .sourceLine) {
        runBackendAction { try await $0.stepInto(granularity: granularity) }
    }

    public func stepOut() {
        runBackendAction { try await $0.stepOut() }
    }

    public func runToAddress(_ address: Address) {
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

    public func setDisassemblyMode(_ mode: DisassemblyMode) {
        disassemblyMode = mode
        Task { await refreshDisassembly(around: selectedDisasmAddress ?? activePC) }
    }

    public func setDisassemblySyntax(_ syntax: DisassemblySyntax) {
        disassemblySyntax = syntax
        runBackendAction {
            try await $0.setDisassemblySyntax(syntax)
            await self.refreshDisassembly(around: self.selectedDisasmAddress ?? self.activePC)
        }
    }

    // MARK: - Breakpoints & Registers

    public func toggleSourceBreakpoint(file: String, line: Int) {
        if let existing = breakpoints.first(where: { $0.location?.file == file && $0.location?.line == line }) {
            removeBreakpoint(id: existing.id)
        } else {
            let kind: BreakpointKind = capabilities.contains(.hardwareBreakpoints) ? .hardware : .software
            addBreakpoint(BreakpointSpec(kind: kind, location: "\(file):\(line)"))
        }
    }

    public func toggleAddressBreakpoint(address: Address) {
        if let existing = breakpoints.first(where: { $0.address == address }) {
            removeBreakpoint(id: existing.id)
        } else {
            let kind: BreakpointKind = capabilities.contains(.hardwareBreakpoints) ? .hardware : .software
            addBreakpoint(BreakpointSpec(kind: kind, location: "*\(address.shortHex)"))
        }
    }

    public func addBreakpoint(_ spec: BreakpointSpec) {
        runBackendAction { backend in
            _ = try await backend.addBreakpoint(spec)
            let updated = try await backend.listBreakpoints()
            await MainActor.run { self.breakpoints = updated }
        }
    }

    public func removeBreakpoint(id: String) {
        runBackendAction { backend in
            try await backend.removeBreakpoint(id: id)
            let updated = try await backend.listBreakpoints()
            await MainActor.run { self.breakpoints = updated }
        }
    }

    public func setBreakpointEnabled(id: String, enabled: Bool) {
        runBackendAction { backend in
            try await backend.setBreakpointEnabled(id: id, enabled: enabled)
            let updated = try await backend.listBreakpoints()
            await MainActor.run { self.breakpoints = updated }
        }
    }

    public func writeRegister(name: String, hexValue: String) {
        runBackendAction { backend in
            try await backend.writeRegister(name: name, hexValue: hexValue)
            await self.refreshAll(forceFull: false)
        }
    }

    public func toggleFlagBit(registerName: String, bit: FlagBit) {
        guard let reg = registers.first(where: { $0.name.lowercased() == registerName.lowercased() }),
              let current = reg.numericValue else { return }
        let mask: UInt64 = 1 << UInt64(bit.bitIndex)
        let toggled = current ^ mask
        writeRegister(name: reg.name, hexValue: Address(toggled).shortHex)
    }

    // MARK: - Navigation & Sync

    public func selectFrame(_ frame: StackFrame) {
        selectedFrameIndex = frame.level
        selectedDisasmAddress = frame.address
        if let loc = frame.location {
            highlightedSourceLine = loc.line
            Task { await loadSourceFile(path: loc.fullPath, focusLine: loc.line) }
        }
        Task {
            await refreshDisassembly(around: frame.address)
            if let backend {
                let frameLocals = (try? await backend.fetchLocals(threadID: nil, frameIndex: frame.level)) ?? []
                self.locals = frameLocals
            }
        }
    }

    public func selectThread(_ thread: ThreadInfo) {
        runBackendAction { backend in
            try await backend.selectThread(id: thread.id)
            await self.refreshAll(forceFull: true)
        }
    }

    public func followInDisassembly(_ address: Address, recordHistory: Bool = true) {
        if recordHistory { navigationHistory.push(address) }
        selectedDisasmAddress = address
        if perspective == .sourceFirst {
            perspective = .hybrid
        }
        Task { await refreshDisassembly(around: address) }
    }

    public func followInHex(_ address: Address, space: MemorySpace? = nil) {
        hexBaseAddress = address
        hexLockExpression = ""
        if let space { hexMemorySpace = space }
        activeBottomTab = .hex
        Task { await refreshHexMemory() }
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

    public func selectDisassemblyInstruction(_ ins: DisassemblyInstruction) {
        selectedDisasmAddress = ins.address
        if let line = ins.sourceLine {
            highlightedSourceLine = line
        }
    }

    public func selectSourceLine(_ line: Int) {
        highlightedSourceLine = line
        if let match = disassemblyItems.first(where: {
            if case .instruction(let ins) = $0.kind { return ins.sourceLine == line }
            return false
        }), case .instruction(let ins) = match.kind {
            selectedDisasmAddress = ins.address
        }
    }

    public func inspectRegisterValue(_ reg: RegisterValue) {
        guard let val = reg.numericValue else { return }
        var le = val.littleEndian
        selectedInspectorBytes = Data(bytes: &le, count: 8)
        selectedInspectorLabel = reg.name
    }

    // MARK: - Watches & Console

    public func addWatch(expression: String) {
        let trimmed = expression.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        runBackendAction { backend in
            let node = try await backend.createWatch(expression: trimmed, frameIndex: self.selectedFrameIndex)
            await MainActor.run { self.watches.append(node) }
        }
    }

    public func executeConsole(_ command: String) {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        appendConsole(.debugger, "(gdb) \(trimmed)\n")
        runBackendAction { backend in
            let out = try await backend.executeConsoleCommand(trimmed)
            if !out.isEmpty {
                await MainActor.run { self.appendConsole(.debugger, out) }
            }
            await self.refreshAll(forceFull: false)
        }
    }

    public func executeMonitor(_ command: String) {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        appendConsole(.monitor, "(qemu) \(trimmed)\n")
        runBackendAction { backend in
            let out = try await backend.executeMonitorCommand(trimmed)
            if !out.isEmpty {
                await MainActor.run { self.appendConsole(.monitor, out) }
            }
            if trimmed.contains("reset") {
                await self.refreshAll(forceFull: true)
            }
        }
    }

    // MARK: - Coalesced Tiered Refresh

    public func refreshAll(forceFull: Bool) async {
        refreshTask?.cancel()
        guard let backend else { return }

        refreshTask = Task { [weak self] in
            guard let self else { return }

            // Tier 1: Critical execution frame (Registers + Stack + Disassembly)
            async let regsTask = backend.fetchRegisters(threadID: nil, frameIndex: self.selectedFrameIndex)
            async let framesTask = backend.fetchStackFrames(threadID: nil, range: 0..<32)

            let newRegs = (try? await regsTask) ?? self.registers
            let newFrames = (try? await framesTask) ?? self.stackFrames
            guard !Task.isCancelled else { return }

            self.changedRegisterNames = DiffEngine.changedRegisters(previous: self.registers, current: newRegs)
            self.registers = newRegs
            self.stackFrames = newFrames

            let pcRegName = self.architecture.programCounterRegister
            let resolvedPC = newRegs.first(where: { $0.name.lowercased() == pcRegName })?.numericValue.map(Address.init)
                ?? newFrames.first?.address
            if let resolvedPC {
                self.activePC = resolvedPC
                self.selectedDisasmAddress = resolvedPC
            }

            if let topFrame = newFrames.first, let loc = topFrame.location {
                self.activeSourceLine = loc.line
                self.highlightedSourceLine = loc.line
                await self.loadSourceFile(path: loc.fullPath, focusLine: loc.line)
            }

            await self.refreshDisassembly(around: self.activePC)
            guard !Task.isCancelled else { return }

            // Tier 2: Secondary panels (Locals, Threads, Breakpoints, Hex, Stack, Regions)
            async let localsTask = backend.fetchLocals(threadID: nil, frameIndex: self.selectedFrameIndex)
            async let threadsTask = backend.fetchThreads()
            async let bpsTask = backend.listBreakpoints()

            let newLocals = (try? await localsTask) ?? self.locals
            let newThreads = (try? await threadsTask) ?? self.threads
            let newBps = (try? await bpsTask) ?? self.breakpoints
            guard !Task.isCancelled else { return }

            self.changedVariableNames = DiffEngine.changedVariables(previous: self.locals, current: newLocals)
            self.locals = newLocals
            self.threads = newThreads
            self.breakpoints = newBps

            await self.refreshHexMemory()
            await self.refreshStackMemory()

            if forceFull || self.memoryRegions.isEmpty {
                let regions = (try? await backend.fetchMemoryRegions()) ?? []
                if !Task.isCancelled { self.memoryRegions = regions }
            }
        }
        await refreshTask?.value
    }

    public func refreshDisassembly(around address: Address?) async {
        guard let backend, let addr = address else { return }
        let range = DisassemblyRange.aroundAddress(addr, bytesBefore: 64, bytesAfter: 192)
        if let items = try? await backend.disassemble(range: range, mode: disassemblyMode) {
            self.disassemblyItems = items
            self.branchArrows = BranchAnalyzer.analyze(
                items: items,
                architecture: architecture,
                activePC: activePC,
                registers: registers
            )
        }
    }

    public func refreshHexMemory() async {
        guard let backend else { return }
        if !hexLockExpression.isEmpty {
            if let eval = try? await backend.evaluateExpression(hexLockExpression, frameIndex: selectedFrameIndex),
               let resolved = Address(hexString: eval.value) {
                hexBaseAddress = resolved
            }
        }
        if let chunk = try? await backend.readMemory(address: hexBaseAddress, count: 256, space: hexMemorySpace) {
            changedHexOffsets = DiffEngine.changedMemoryOffsets(previous: hexChunk, current: chunk)
            hexChunk = chunk
        }
    }

    public func refreshStackMemory() async {
        guard let backend else { return }
        let spName = architecture.stackPointerRegister
        guard let spVal = registers.first(where: { $0.name.lowercased() == spName })?.numericValue else { return }
        let spAddr = Address(spVal)
        stackPointerAddress = spAddr
        stackChunk = try? await backend.readMemory(address: spAddr, count: 128, space: .virtual)
    }

    private func loadSourceFile(path: String, focusLine: Int) async {
        if activeSourceFile == path && !activeSourceLines.isEmpty { return }
        if let lines = await sourceCache.lines(for: path, backend: backend) {
            activeSourceFile = path
            activeSourceLines = lines
        }
    }

    // MARK: - Event Pump & Helpers

    private func startEventPump(for backend: any DebuggerBackend) {
        eventPumpTask?.cancel()
        eventPumpTask = Task { [weak self] in
            for await event in backend.events {
                guard let self else { break }
                await self.handleEvent(event)
            }
        }
    }

    private func handleEvent(_ event: DebugEvent) async {
        switch event {
        case .connected(let info):
            sessionInfo = info
            architecture = info.architecture
        case .running:
            status = .running
        case .stopped(let stop):
            status = .paused(stop)
            if let pc = stop.address {
                activePC = pc
                navigationHistory.push(pc)
            }
            selectedFrameIndex = 0
            await refreshAll(forceFull: false)
        case .threadsChanged(let list):
            threads = list
        case .breakpointsChanged(let list):
            breakpoints = list
        case .consoleOutput(let stream, let text):
            appendConsole(stream, text)
        case .disconnected(let reason):
            status = .disconnected
            if let reason { appendConsole(.log, "\(reason)\n") }
        case .error(let msg):
            appendConsole(.log, "Error: \(msg)\n")
        case .symbolsLoaded(let mod):
            appendConsole(.log, "Loaded symbols: \(mod.name)\n")
        }
    }

    private func appendConsole(_ stream: ConsoleStream, _ text: String) {
        consoleLines.append(ConsoleLine(stream: stream, text: text))
        if consoleLines.count > 2000 {
            consoleLines.removeFirst(consoleLines.count - 2000)
        }
    }

    private func runBackendAction(_ operation: @escaping @MainActor (any DebuggerBackend) async throws -> Void) {
        guard let backend else { return }
        Task {
            do {
                try await operation(backend)
            } catch {
                self.appendConsole(.log, "Error: \(error.localizedDescription)\n")
            }
        }
    }
}
