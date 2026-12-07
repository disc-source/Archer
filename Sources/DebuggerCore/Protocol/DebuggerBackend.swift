import Foundation

public struct BackendCapabilities: OptionSet, Sendable, Hashable {
    public let rawValue: UInt64
    public init(rawValue: UInt64) { self.rawValue = rawValue }

    public static let hardwareBreakpoints  = Self(rawValue: 1 << 0)
    public static let hardwareWatchpoints  = Self(rawValue: 1 << 1)
    public static let mixedDisassembly     = Self(rawValue: 1 << 2)
    public static let memoryWrite          = Self(rawValue: 1 << 3)
    public static let registerWrite        = Self(rawValue: 1 << 4)
    public static let setNextStatement     = Self(rawValue: 1 << 5)
    public static let rawConsole           = Self(rawValue: 1 << 6)
    public static let monitorCommands      = Self(rawValue: 1 << 7)
    public static let physicalMemoryRead   = Self(rawValue: 1 << 8)
    public static let dynamicArchSwitch    = Self(rawValue: 1 << 9)
    public static let symbolRelocation     = Self(rawValue: 1 << 10)
    public static let reverseExecution     = Self(rawValue: 1 << 11)
    public static let symbolTable          = Self(rawValue: 1 << 12)
    /// Loads a debug-symbol file for an already loaded image, with no relocation (e.g. a dSYM).
    public static let debugSymbolLoading   = Self(rawValue: 1 << 13)
    /// Reports its protocol traffic as `.wire` console output (the `--log-traffic` launch flag).
    public static let wireTrafficLog       = Self(rawValue: 1 << 14)
}

public enum DebugEvent: Sendable {
    case connected(SessionInfo)
    case running(threadID: String?)
    case stopped(StopInfo)
    case threadsChanged([ThreadInfo])
    case breakpointsChanged([Breakpoint])
    case symbolsLoaded(SymbolModule)
    case consoleOutput(ConsoleStream, String)
    case disconnected(reason: String?)
    case error(String)
}

/// Pluggable backend interface implemented by debugger drivers (e.g., MockBackend).
public protocol DebuggerBackend: Actor {
    nonisolated var id: String { get }
    nonisolated var displayName: String { get }
    /// Short name of the debugger behind the backend ("GDB", "LLDB"): the title of its console
    /// tab and, lowercased, its prompt.
    nonisolated var debuggerName: String { get }
    nonisolated var capabilities: BackendCapabilities { get }
    nonisolated var events: AsyncStream<DebugEvent> { get }

    // MARK: - Session & Target Lifecycle
    func testConnection(config: TargetConnectionConfig) async -> ConnectionTestResult
    /// Reads settings (e.g. executable, working directory) from the target with a short-lived
    /// probe that must leave the target as it found it. Never affects a live session.
    func fetchConnectionDetails(config: TargetConnectionConfig) async -> ConnectionDetailsResult
    func connect(config: TargetConnectionConfig) async throws -> SessionInfo
    func disconnect(killTarget: Bool) async throws
    func loadSymbols(path: String, textOffset: Address?) async throws
    func setArchitecture(_ arch: TargetArchitecture) async throws
    func setDisassemblySyntax(_ syntax: DisassemblySyntax) async throws

    // MARK: - Execution Control
    func continueExecution() async throws
    func interrupt() async throws
    func stepOver(granularity: StepGranularity) async throws
    func stepInto(granularity: StepGranularity) async throws
    func stepOut() async throws
    func runToAddress(_ address: Address) async throws
    func setProgramCounter(_ address: Address) async throws

    // MARK: - Breakpoints & Watchpoints
    func addBreakpoint(_ spec: BreakpointSpec) async throws -> Breakpoint
    func removeBreakpoint(id: String) async throws
    func setBreakpointEnabled(id: String, enabled: Bool) async throws
    func setBreakpointCondition(id: String, condition: String?) async throws
    func listBreakpoints() async throws -> [Breakpoint]

    // MARK: - Inspection
    func fetchThreads() async throws -> [ThreadInfo]
    func selectThread(id: String) async throws
    func fetchStackFrames(threadID: String?, range: Range<Int>) async throws -> [StackFrame]
    func fetchRegisters(threadID: String?, frameIndex: Int) async throws -> [RegisterValue]
    func writeRegister(name: String, hexValue: String) async throws

    // MARK: - Disassembly & Source
    func disassemble(range: DisassemblyRange, mode: DisassemblyMode) async throws -> [DisassemblyItem]
    func fetchVirtualSource(path: String) async -> String?
    func fetchSourceFiles() async throws -> [String]
    /// Function and variable symbols of every loaded object file (`symbolTable`).
    func fetchSymbols() async throws -> [SymbolInfo]

    // MARK: - Memory & Regions
    func readMemory(address: Address, count: Int, space: MemorySpace) async throws -> MemoryChunk
    func writeMemory(address: Address, bytes: Data) async throws
    func fetchMemoryRegions() async throws -> [MemoryRegion]

    // MARK: - Variables & Expressions
    func fetchLocals(threadID: String?, frameIndex: Int) async throws -> [VariableNode]
    func createWatch(expression: String, frameIndex: Int) async throws -> VariableNode
    func expandVariable(id: String) async throws -> [VariableNode]
    func updateVariables() async throws -> [VariableDelta]
    func evaluateExpression(_ expr: String, frameIndex: Int) async throws -> EvalResult

    // MARK: - Console & Monitor
    func executeConsoleCommand(_ command: String) async throws -> String
    func executeMonitorCommand(_ command: String) async throws -> String
}

public extension DebuggerBackend {
    nonisolated var debuggerName: String { "Debugger" }
    func fetchConnectionDetails(config: TargetConnectionConfig) async -> ConnectionDetailsResult {
        .unsupported(displayName)
    }
    func fetchVirtualSource(path: String) async -> String? { nil }
    func fetchSourceFiles() async throws -> [String] { [] }
    func fetchSymbols() async throws -> [SymbolInfo] {
        throw BackendError.unsupportedCapability("symbolTable")
    }
    func setDisassemblySyntax(_ syntax: DisassemblySyntax) async throws {}
}

public struct BackendDescriptor: Identifiable, Sendable {
    public let id: String
    public let displayName: String
    public let subtitle: String
    public let capabilities: BackendCapabilities
    /// SF Symbol shown on the backend's card in the connection form.
    public let iconName: String
    /// The settings the connection form shows for this backend, in order.
    public let connectionFields: [ConnectionField]
    /// The file it debugs, for the connection form's "what you'll get" report; nil when it takes none.
    public let targetFiles: TargetFileSupport?
    /// Renders this backend's tagged wire / stderr lines in the console, if it logs any.
    public let logFormatter: (any WireLogFormatter)?
    public let factory: @Sendable () -> any DebuggerBackend

    public init(
        id: String,
        displayName: String,
        subtitle: String,
        capabilities: BackendCapabilities,
        iconName: String = "network",
        connectionFields: [ConnectionField] = [],
        targetFiles: TargetFileSupport? = nil,
        logFormatter: (any WireLogFormatter)? = nil,
        factory: @escaping @Sendable () -> any DebuggerBackend
    ) {
        self.id = id
        self.displayName = displayName
        self.subtitle = subtitle
        self.capabilities = capabilities
        self.iconName = iconName
        self.connectionFields = connectionFields
        self.targetFiles = targetFiles
        self.logFormatter = logFormatter
        self.factory = factory
    }
}

/// Thread-safe registry of available pluggable debugger backends.
public final class BackendRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private var descriptors: [BackendDescriptor] = []

    public init() {}

    /// Adds `descriptor`, or replaces the one with its id in place (keeping the card order).
    public func register(_ descriptor: BackendDescriptor) {
        lock.lock()
        defer { lock.unlock() }
        if let index = descriptors.firstIndex(where: { $0.id == descriptor.id }) {
            descriptors[index] = descriptor
        } else {
            descriptors.append(descriptor)
        }
    }

    public func allDescriptors() -> [BackendDescriptor] {
        lock.lock()
        defer { lock.unlock() }
        return descriptors
    }

    /// The console wire-log formatters of every registered backend.
    public func wireLogFormatters() -> [any WireLogFormatter] {
        allDescriptors().compactMap(\.logFormatter)
    }

    public func makeBackend(id: String) -> (any DebuggerBackend)? {
        lock.lock()
        let desc = descriptors.first { $0.id == id }
        lock.unlock()
        return desc?.factory()
    }
}
