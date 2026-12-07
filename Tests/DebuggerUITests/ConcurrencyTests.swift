import XCTest
import Foundation
import DebuggerCore
@testable import DebuggerUI
@testable import ConnectionUI

/// Backend stand-in with scriptable delays: every call answers with empty data, except that
/// `disassemble` and `readMemory` take `delays[n]` for their n-th call and echo what was asked
/// (the address, the memory space), and `connect` can be made slow and failing.
private actor ScriptedBackend: DebuggerBackend {
    nonisolated let id: String
    nonisolated let displayName = "Scripted"
    nonisolated let capabilities: BackendCapabilities = []
    nonisolated let events: AsyncStream<DebugEvent>

    private let delays: [Duration]
    private let connectDelay: Duration
    private let connectFails: Bool
    private let isRemote: Bool
    private let onDisconnect: @Sendable (_ killTarget: Bool) -> Void
    private var disassembleCalls = 0
    private var readCalls = 0
    private var symbolResult: Result<[SymbolInfo], BackendError> = .success([])
    private(set) var symbolCalls = 0

    init(id: String = "scripted", delays: [Duration] = [], connectDelay: Duration = .zero, connectFails: Bool = false,
         details: ConnectionDetailsResult? = nil, events: AsyncStream<DebugEvent> = AsyncStream { _ in },
         isRemote: Bool = false, onDisconnect: @escaping @Sendable (_ killTarget: Bool) -> Void = { _ in }) {
        self.id = id
        self.isRemote = isRemote
        self.onDisconnect = onDisconnect
        self.events = events
        self.details = details
        self.delays = delays
        self.connectDelay = connectDelay
        self.connectFails = connectFails
    }

    func setSymbols(_ result: Result<[SymbolInfo], BackendError>) { symbolResult = result }

    /// Console commands fail with this debugger message, like a gdb `^error` reply.
    private var consoleFailure: String?
    func setConsoleFailure(_ message: String?) { consoleFailure = message }

    func fetchSymbols() async throws -> [SymbolInfo] {
        symbolCalls += 1
        return try symbolResult.get()
    }

    private func delay(forCall n: Int) -> Duration { n < delays.count ? delays[n] : .zero }

    private var details: ConnectionDetailsResult?

    func fetchConnectionDetails(config: TargetConnectionConfig) async -> ConnectionDetailsResult {
        details ?? .unsupported(displayName)
    }

    func testConnection(config: TargetConnectionConfig) async -> ConnectionTestResult {
        ConnectionTestResult(success: true, summary: "", checks: [])
    }

    func connect(config: TargetConnectionConfig) async throws -> SessionInfo {
        try? await Task.sleep(for: connectDelay)
        if connectFails { throw BackendError.launchFailed("scripted failure") }
        return SessionInfo(backendID: id, targetTitle: id, architecture: .x86_64, initialPC: Address(0x1000), isRemote: isRemote)
    }

    func disassemble(range: DisassemblyRange, mode: DisassemblyMode) async throws -> [DisassemblyItem] {
        let call = disassembleCalls
        disassembleCalls += 1
        try? await Task.sleep(for: delay(forCall: call))
        switch range {
        case .aroundAddress(let address, _, _):
            return [DisassemblyItem(sourceFile: address.shortHex, line: 1)]
        case .addressRange(let start, let end):
            return [DisassemblyItem(sourceFile: "\(start.shortHex)-\(end.shortHex)", line: 1)]
        case .sourceFile:
            return []
        }
    }

    func readMemory(address: Address, count: Int, space: MemorySpace) async throws -> MemoryChunk {
        let call = readCalls
        readCalls += 1
        try? await Task.sleep(for: delay(forCall: call))
        return MemoryChunk(address: address, space: space, bytes: Data([0]))
    }

    func disconnect(killTarget: Bool) async throws { onDisconnect(killTarget) }
    func loadSymbols(path: String, textOffset: Address?) async throws {}
    func setArchitecture(_ arch: TargetArchitecture) async throws {}
    func continueExecution() async throws {}
    func interrupt() async throws {}
    func stepOver(granularity: StepGranularity) async throws {}
    func stepInto(granularity: StepGranularity) async throws {}
    func stepOut() async throws {}
    func runToAddress(_ address: Address) async throws {}
    func setProgramCounter(_ address: Address) async throws {}
    func addBreakpoint(_ spec: BreakpointSpec) async throws -> Breakpoint { throw BackendError.cancelled }
    func removeBreakpoint(id: String) async throws {}
    func setBreakpointEnabled(id: String, enabled: Bool) async throws {}
    func setBreakpointCondition(id: String, condition: String?) async throws {}
    func listBreakpoints() async throws -> [Breakpoint] { [] }
    func fetchThreads() async throws -> [ThreadInfo] { [] }
    func selectThread(id: String) async throws {}
    func fetchStackFrames(threadID: String?, range: Range<Int>) async throws -> [StackFrame] { [] }
    func fetchRegisters(threadID: String?, frameIndex: Int) async throws -> [RegisterValue] { [] }
    func writeRegister(name: String, hexValue: String) async throws {}
    func writeMemory(address: Address, bytes: Data) async throws {}
    func fetchMemoryRegions() async throws -> [MemoryRegion] { [] }
    func fetchLocals(threadID: String?, frameIndex: Int) async throws -> [VariableNode] { [] }
    func createWatch(expression: String, frameIndex: Int) async throws -> VariableNode { throw BackendError.cancelled }
    func expandVariable(id: String) async throws -> [VariableNode] { [] }
    func updateVariables() async throws -> [VariableDelta] { [] }
    func evaluateExpression(_ expr: String, frameIndex: Int) async throws -> EvalResult { throw BackendError.cancelled }
    func executeConsoleCommand(_ command: String) async throws -> String {
        if let consoleFailure { throw BackendError.commandFailed(command: command, message: consoleFailure) }
        return ""
    }
    func executeMonitorCommand(_ command: String) async throws -> String { "" }
}

/// Minimal session that hands a backend to a feature store.
@MainActor
private final class BackendSession: DebugSession {
    var backend: (any DebuggerBackend)?
    var status: SessionStatus = .paused(StopInfo(reason: .paused))
    var architecture: TargetArchitecture = .x86_64
    var capabilities: BackendCapabilities = []
    var activePC: Address?
    var selectedFrameIndex = 0
    var currentThreadID: String?
    var registerValues: [RegisterValue] = []
    var topFrameLocation: SourceLocation?
    var referencedSourcePaths: [String] = []
    var logged: [String] = []
    /// Runs `runBackendAction` operations, reporting what they throw, as `DebugStore` does.
    var runsActions = false

    init(backend: any DebuggerBackend) { self.backend = backend }

    func beginLoading(_ label: String) -> UUID { UUID() }
    func endLoading(_ token: UUID) {}
    func report(_ message: String) { logged.append(message) }
    func runBackendAction(_ operation: @escaping @MainActor (any DebuggerBackend) async throws -> Void) {
        guard runsActions, let backend else { return }
        Task {
            do { try await operation(backend) } catch { self.report(error.localizedDescription) }
        }
    }
    func refreshAll(forceFull: Bool) async {}
    func syncWorkspaceToSourceFile(path: String, line: Int?) async {}
}

/// Upper-cases lines tagged `[UP]`.
private struct UpperWireFormatter: WireLogFormatter {
    func format(_ line: String, timestamp: Date?, prettyPrint: Bool) -> [StyledLogSpan]? {
        Self.body(of: line, tag: "[UP]").map { [StyledLogSpan($0.uppercased(), kind: .command)] }
    }
}

/// Ordering and supersession rules of the store's async work.
final class ConcurrencyTests: XCTestCase {
    /// Runs the main run loop (and so main-actor tasks) until `condition` holds or `timeout` passes.
    @MainActor
    private func spin(timeout: TimeInterval = 2, until condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.005))
        }
    }

    @MainActor
    private func spin(for seconds: TimeInterval) {
        spin(timeout: seconds) { false }
    }

    @MainActor
    func testConsoleKeepsAppendOrder() {
        let console = ConsoleStore()
        let texts = (0..<300).map { "line \($0)\n" }
        for text in texts { console.append(.debugger, text) }
        spin { console.lines.count == texts.count }
        XCTAssertEqual(console.lines.map(\.text), texts)
    }

    @MainActor
    func testARejectedCommandShowsTheDebuggersReplyNotAnArcherError() {
        let backend = ScriptedBackend()
        let session = BackendSession(backend: backend)
        session.runsActions = true
        let console = ConsoleStore()
        console.session = session
        Task { await backend.setConsoleFailure("No symbol \"foo\" in current context.") }
        spin(for: 0.05)

        console.execute("print foo")
        spin { console.lines.count == 2 }
        XCTAssertEqual(console.lines.map(\.stream), [.debugger, .debugger])
        XCTAssertEqual(console.lines.map(\.text), ["(debugger) print foo\n", "No symbol \"foo\" in current context.\n"])
        XCTAssertTrue(session.logged.isEmpty, "the debugger's reply is not an Archer error: \(session.logged)")
    }

    @MainActor
    func testConsoleKeepsWireLinesApartAndClearsThemAlone() {
        let console = ConsoleStore()
        console.append(.target, "hello\n")
        console.append(.wire, "[MI3 >>>] 1-exec-continue\n")
        console.append(.log, "note\n")
        spin { console.lines.count == 2 && console.wireLines.count == 1 }
        XCTAssertEqual(console.lines.map(\.text), ["hello\n", "note\n"])
        XCTAssertEqual(console.wireLines.map(\.text), ["[MI3 >>>] 1-exec-continue\n"])

        console.handle(WireLogPanelAction.clear)
        XCTAssertTrue(console.wireLines.isEmpty)
        XCTAssertEqual(console.lines.count, 2, "clearing the wire log keeps the console")
    }

    @MainActor
    func testConsoleRoutesTaggedLinesToWireFormatters() {
        let console = ConsoleStore(wireFormatters: { [UpperWireFormatter()] })
        console.append(.log, "[UP] shout\n")
        console.append(.log, "quiet\n")
        spin { console.lines.count == 2 }
        XCTAssertEqual(console.lines.first?.prettySpans, [StyledLogSpan("SHOUT", kind: .command)])
        XCTAssertEqual(console.lines.first?.compactSpans, [StyledLogSpan("SHOUT", kind: .command)])
        XCTAssertEqual(console.lines.last?.prettySpans.contains(StyledLogSpan("[LOG] ", kind: .badgeSystem)), true)
    }

    @MainActor
    func testSymbolsStoreLoadsSortedAndKeepsRowsOnFailure() {
        let backend = ScriptedBackend()
        let symbols = SymbolsStore()
        let high = SymbolInfo(name: "high", kind: .function, address: Address(0x2000))
        let low = SymbolInfo(name: "low", kind: .variable, address: Address(0x1000))
        XCTAssertTrue(symbols.isStale)

        Task {
            await backend.setSymbols(.success([high, low]))
            try? await symbols.reload(using: backend)
        }
        spin { !symbols.isStale }
        XCTAssertEqual(symbols.symbols.map(\.name), ["low", "high"], "sorted by address")
        XCTAssertNil(symbols.loadError)
        XCTAssertFalse(symbols.isLoading)

        // A failed reload keeps the table, records the error, and doesn't retry on every stop.
        symbols.invalidate()
        XCTAssertTrue(symbols.isStale)
        Task {
            await backend.setSymbols(.failure(.commandFailed(command: "symbols", message: "boom")))
            try? await symbols.reload(using: backend)
        }
        spin { !symbols.isStale }
        XCTAssertEqual(symbols.symbols.count, 2)
        XCTAssertNotNil(symbols.loadError)

        symbols.reset()
        XCTAssertTrue(symbols.symbols.isEmpty)
        XCTAssertTrue(symbols.isStale)
        XCTAssertNil(symbols.loadError)
    }

    @MainActor
    func testDisassemblyLatestRequestWins() {
        // The first request is slow and would finish last; the second must still be what's shown.
        let session = BackendSession(backend: ScriptedBackend(delays: [.milliseconds(300), .milliseconds(10)]))
        let disassembly = DisassemblyStore(defaults: UserDefaults(suiteName: "archer-tests-\(UUID().uuidString)")!)
        disassembly.session = session

        disassembly.requestRefresh(around: Address(0x1000))
        disassembly.requestRefresh(around: Address(0x2000))
        spin(for: 0.6)

        XCTAssertEqual(disassembly.items.map(\.id), ["src:\(Address(0x2000).shortHex):1"])
        XCTAssertTrue(session.logged.isEmpty, "a cancelled load is not an error: \(session.logged)")
    }

    @MainActor
    func testSectionListsWholeRangeUntilALoadAroundAnAddress() {
        let session = BackendSession(backend: ScriptedBackend())
        let disassembly = DisassemblyStore(defaults: UserDefaults(suiteName: "archer-tests-\(UUID().uuidString)")!)
        disassembly.session = session
        let text = DisassemblySection(name: ".text", start: Address(0x1000), end: Address(0x5000))
        let rangeID = "src:\(Address(0x1000).shortHex)-\(Address(0x5000).shortHex):1"

        disassembly.requestSection(text)
        XCTAssertEqual(disassembly.section, text)
        spin { !disassembly.items.isEmpty }
        XCTAssertEqual(disassembly.items.map(\.id), [rangeID])

        // Display changes reload the section, not a window around the focus.
        disassembly.setMode(.mixedSourceAndAssembly)
        spin(for: 0.1)
        XCTAssertEqual(disassembly.section, text)
        XCTAssertEqual(disassembly.items.map(\.id), [rangeID])

        // A load around an address (a stop, a jump elsewhere) leaves the section.
        disassembly.requestRefresh(around: Address(0x9000))
        spin { disassembly.section == nil && disassembly.items.first?.id != rangeID }
        XCTAssertNil(disassembly.section)
        XCTAssertEqual(disassembly.items.map(\.id), ["src:\(Address(0x9000).shortHex):1"])
    }

    @MainActor
    func testCancelledDisassemblyLoadLeavesItemsUntouched() {
        let session = BackendSession(backend: ScriptedBackend(delays: [.milliseconds(200)]))
        let disassembly = DisassemblyStore(defaults: UserDefaults(suiteName: "archer-tests-\(UUID().uuidString)")!)
        disassembly.session = session

        disassembly.requestRefresh(around: Address(0x1000))
        disassembly.cancelLoads()
        spin(for: 0.4)

        XCTAssertTrue(disassembly.items.isEmpty)
    }

    @MainActor
    func testHexLatestRequestWins() {
        let session = BackendSession(backend: ScriptedBackend(delays: [.milliseconds(300), .milliseconds(10)]))
        let memory = MemoryStore()
        memory.session = session

        memory.requestHexRefresh()
        memory.setHexSpace(.physical)
        spin(for: 0.6)

        XCTAssertEqual(memory.hexChunk?.space, .physical)
        XCTAssertTrue(session.logged.isEmpty, "a cancelled read is not an error: \(session.logged)")
    }

    @MainActor
    func testSupersededConnectDoesNotClobberNewerSession() {
        let registry = BackendRegistry()
        registry.register(BackendDescriptor(id: "slow", displayName: "Slow", subtitle: "", capabilities: []) {
            ScriptedBackend(id: "slow", connectDelay: .milliseconds(300), connectFails: true)
        })
        registry.register(BackendDescriptor(id: "fast", displayName: "Fast", subtitle: "", capabilities: []) {
            ScriptedBackend(id: "fast")
        })
        let name = "archer-tests-\(UUID().uuidString)"
        let store = DebugStore(registry: registry, defaults: UserDefaults(suiteName: name)!)

        Task { await store.connect(config: TargetConnectionConfig(backendID: "slow")) }
        spin(for: 0.05)
        Task { await store.connect(config: TargetConnectionConfig(backendID: "fast")) }
        spin(for: 0.6)

        XCTAssertEqual(store.sessionInfo?.backendID, "fast")
        XCTAssertTrue(store.status.isPaused, "\(store.status)")
        XCTAssertNotNil(store.backend)
    }

    @MainActor
    func testFetchDetailsReportsAndReturnsUpdates() {
        let report = ConnectionTestResult(success: true, summary: "Filled", checks: [])
        let registry = BackendRegistry()
        registry.register(BackendDescriptor(id: "detail", displayName: "Detail", subtitle: "", capabilities: []) {
            ScriptedBackend(id: "detail",
                            details: ConnectionDetailsResult(updates: ["symbolFilePath": .string("/k.elf")], report: report))
        })
        registry.register(BackendDescriptor(id: "plain", displayName: "Plain", subtitle: "", capabilities: []) {
            ScriptedBackend(id: "plain")
        })
        let store = ConnectionStore(registry: registry, defaults: UserDefaults(suiteName: "archer-tests-\(UUID().uuidString)")!)

        var updates: [String: ConnectionValue]?
        Task { updates = await store.fetchDetails(TargetConnectionConfig(backendID: "detail")) }
        spin { updates != nil }
        XCTAssertEqual(updates, ["symbolFilePath": .string("/k.elf")])
        XCTAssertEqual(store.lastDetailsResult, report)
        XCTAssertFalse(store.isFetchingDetails)
        // A draft edit clears the test result but keeps the details report.
        store.clearTestResult()
        XCTAssertEqual(store.lastDetailsResult, report)

        updates = nil
        Task { updates = await store.fetchDetails(TargetConnectionConfig(backendID: "plain")) }
        spin { updates != nil }
        XCTAssertEqual(updates, [:])
        XCTAssertEqual(store.lastDetailsResult?.success, false)
    }

    @MainActor
    func testDisconnectDuringConnectWins() {
        let registry = BackendRegistry()
        registry.register(BackendDescriptor(id: "slow", displayName: "Slow", subtitle: "", capabilities: []) {
            ScriptedBackend(id: "slow", connectDelay: .milliseconds(200))
        })
        let store = DebugStore(registry: registry, defaults: UserDefaults(suiteName: "archer-tests-\(UUID().uuidString)")!)

        Task { await store.connect(config: TargetConnectionConfig(backendID: "slow")) }
        spin(for: 0.05)
        Task { await store.disconnect() }
        spin(for: 0.5)

        XCTAssertEqual(store.status, .disconnected)
        XCTAssertNil(store.backend)
        XCTAssertNil(store.sessionInfo)
    }

    // MARK: - Session lifecycle (one store per session)

    @MainActor
    private func lifecycleStore(connectFails: Bool = false, events: AsyncStream<DebugEvent> = AsyncStream { _ in },
                                made: Counter? = nil, isRemote: Bool = false,
                                onDisconnect: @escaping @Sendable (_ killTarget: Bool) -> Void = { _ in }) -> DebugStore {
        let made = made ?? Counter()
        let registry = BackendRegistry()
        registry.register(BackendDescriptor(id: "life", displayName: "Life", subtitle: "", capabilities: []) {
            made.value += 1
            return ScriptedBackend(id: "life", connectFails: connectFails, events: events,
                                   isRemote: isRemote, onDisconnect: onDisconnect)
        })
        return DebugStore(registry: registry, config: TargetConnectionConfig(backendID: "life"),
                          defaults: UserDefaults(suiteName: "archer-tests-\(UUID().uuidString)")!)
    }

    @MainActor
    func testOnCloseFiresOnceWhenTheUserEndsTheSession() {
        let store = lifecycleStore()
        var closed = 0
        store.onClose = { closed += 1 }
        Task { await store.connect(config: store.config) }
        spin { store.status.isConnected }
        XCTAssertEqual(closed, 0)

        store.handle(ToolbarAction.switchBackend)
        spin { closed > 0 }
        XCTAssertEqual(closed, 1)
        XCTAssertEqual(store.status, .disconnected)

        Task { await store.disconnect() }
        spin(for: 0.05)
        XCTAssertEqual(closed, 1, "fires once")
    }

    @MainActor
    func testFailedConnectKeepsTheErrorAndStaysOpen() {
        let store = lifecycleStore(connectFails: true)
        var closed = 0
        store.onClose = { closed += 1 }
        let config = TargetConnectionConfig(backendID: "life", settings: ["x": .string("1")])
        Task { await store.connect(config: config) }
        spin { if case .error = store.status { return true } else { return false } }

        XCTAssertEqual(store.status, .error(BackendError.launchFailed("scripted failure").localizedDescription))
        XCTAssertEqual(closed, 0, "the connection screen shows the error; the session isn't closed")
        XCTAssertEqual(store.config, config)
    }

    @MainActor
    func testBackendGoingAwayClosesTheSession() {
        let (events, continuation) = AsyncStream<DebugEvent>.makeStream()
        let store = lifecycleStore(events: events)
        var closed = 0
        store.onClose = { closed += 1 }
        Task { await store.connect(config: store.config) }
        spin { store.status.isConnected }

        continuation.yield(.disconnected(reason: "target gone"))
        spin { closed > 0 }
        XCTAssertEqual(closed, 1)
        XCTAssertEqual(store.status, .disconnected)
    }

    @MainActor
    func testRestartAfterExitReconnectsWithTheSessionConfig() {
        let (events, continuation) = AsyncStream<DebugEvent>.makeStream()
        let made = Counter()
        let store = lifecycleStore(events: events, made: made)
        var closed = 0
        store.onClose = { closed += 1 }
        Task { await store.connect(config: store.config) }
        spin { store.status.isConnected }
        XCTAssertEqual(made.value, 1)

        continuation.yield(.stopped(StopInfo(reason: .exited, address: nil)))
        spin { store.status.isExited }
        store.continueExecution()
        spin { made.value == 2 && store.status.isPaused }

        XCTAssertEqual(made.value, 2, "a new backend for the restart")
        XCTAssertEqual(store.sessionInfo?.backendID, "life")
        XCTAssertEqual(closed, 0, "a restart keeps the session open")
    }

    /// Stop ends the target but keeps the session: the backend's trailing `.disconnected`
    /// must not close the window, and Continue then restarts with the same config.
    @MainActor
    func testStopKeepsTheSessionOpenAndRestartReconnects() {
        let (events, continuation) = AsyncStream<DebugEvent>.makeStream()
        let made = Counter()
        let kills = Recorder()
        let store = lifecycleStore(events: events, made: made) { kill in
            kills.append(kill)
            continuation.yield(.disconnected(reason: "Disconnected"))
        }
        var closed = 0
        store.onClose = { closed += 1 }
        Task { await store.connect(config: store.config) }
        spin { store.status.isPaused }

        store.handle(ToolbarAction.stop)
        spin { store.status.isExited }
        spin(for: 0.1)

        XCTAssertTrue(store.status.isExited)
        XCTAssertEqual(closed, 0, "Stop keeps the workspace open")
        XCTAssertEqual(kills.values, [true], "a local target is killed")
        XCTAssertNil(store.backend)
        XCTAssertEqual(store.sessionInfo?.backendID, "life", "the badge keeps the session title")
        XCTAssertFalse(ExecutionControlsModel(status: store.status).canStop)

        store.continueExecution()
        spin { made.value == 2 && store.status.isPaused }
        XCTAssertEqual(made.value, 2, "Restart makes a new backend")
        XCTAssertEqual(closed, 0)
    }

    @MainActor
    func testStopDetachesARemoteTargetInsteadOfKillingIt() {
        let kills = Recorder()
        let store = lifecycleStore(isRemote: true) { kills.append($0) }
        Task { await store.connect(config: store.config) }
        spin { store.status.isPaused }

        Task { await store.stop() }
        spin { store.status.isExited }
        XCTAssertEqual(kills.values, [false], "the gdbstub must survive so Restart can reconnect")
    }

    @MainActor
    func testStopWhileConnectingReturnsToTheConnectionScreen() {
        let registry = BackendRegistry()
        registry.register(BackendDescriptor(id: "slow", displayName: "Slow", subtitle: "", capabilities: []) {
            ScriptedBackend(id: "slow", connectDelay: .milliseconds(200))
        })
        let store = DebugStore(registry: registry, config: TargetConnectionConfig(backendID: "slow"),
                               defaults: UserDefaults(suiteName: "archer-tests-\(UUID().uuidString)")!)
        var closed = 0
        store.onClose = { closed += 1 }
        Task { await store.connect(config: store.config) }
        spin(for: 0.05)
        XCTAssertEqual(store.status, .connecting)
        Task { await store.stop() }
        spin(for: 0.5)

        XCTAssertEqual(store.status, .disconnected)
        XCTAssertEqual(closed, 1)
    }
}

/// Records values from a Sendable closure.
private final class Recorder: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [Bool] = []
    var values: [Bool] { lock.withLock { items } }
    func append(_ value: Bool) { lock.withLock { items.append(value) } }
}

/// Counts backend instances; the registry's factory is a Sendable closure.
private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int {
        get { lock.withLock { count } }
        set { lock.withLock { count = newValue } }
    }
}
