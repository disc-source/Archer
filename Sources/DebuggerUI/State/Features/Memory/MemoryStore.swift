import Foundation
import Observation
import DebuggerCore

/// Hex dump, stack memory, memory map, and the bytes shown in the value inspector.
@Observable
@MainActor
public final class MemoryStore {
    // Hex dump
    public internal(set) var hexBaseAddress = Address(0xffff800000208000)
    /// When set, the hex base is re-evaluated from this expression on every refresh (e.g. `$sp`).
    public internal(set) var hexLockExpression = ""
    public internal(set) var hexMemorySpace: MemorySpace = .virtual
    /// Bytes read at the hex base on each refresh.
    public internal(set) var hexByteCount = MemoryStore.defaultHexByteCount
    public nonisolated static let defaultHexByteCount = 256
    public internal(set) var hexChunk: MemoryChunk?
    public internal(set) var changedHexOffsets: Set<Int> = []
    /// Whether the hex base was placed by the user or by the first automatic anchor.
    private var hasAnchoredHex = false

    // Value inspector
    public internal(set) var inspectorBytes = Data()
    public internal(set) var inspectorLabel = ""

    // Stack
    public internal(set) var stackChunk: MemoryChunk?
    public internal(set) var stackPointerAddress: Address?

    // Memory map
    public internal(set) var regions: [MemoryRegion] = []

    @ObservationIgnored weak var session: (any DebugSession)?
    /// The hex read in flight; a newer read cancels it so the latest request always wins.
    @ObservationIgnored private var hexTask: Task<Void, Never>?

    init() {}

    /// Points the hex dump at `address` (and optionally a memory space), clearing any expression lock.
    /// Reads `count` bytes from then on, or the default amount when nil. The caller refreshes.
    func showHex(at address: Address, space: MemorySpace?, count: Int? = nil) {
        hexBaseAddress = address
        hexByteCount = max(1, count ?? Self.defaultHexByteCount)
        hasAnchoredHex = true
        hexLockExpression = ""
        if let space { hexMemorySpace = space }
    }

    /// Locks the hex base to an expression and refreshes.
    public func lockHex(expression: String) {
        hexLockExpression = expression
        hexByteCount = Self.defaultHexByteCount
        requestHexRefresh()
    }

    public func setHexSpace(_ space: MemorySpace) {
        hexMemorySpace = space
        requestHexRefresh()
    }

    public func inspect(bytes: Data, label: String) {
        inspectorBytes = bytes
        inspectorLabel = label
    }

    public func write(address: Address, bytes: Data) {
        guard !bytes.isEmpty else { return }
        session?.runBackendAction { backend in
            try await backend.writeMemory(address: address, bytes: bytes)
            await self.refreshHex()
            await self.refreshStack()
        }
    }

    /// Starts a hex refresh without waiting for it, cancelling any read in flight.
    public func requestHexRefresh() {
        startHexRead()
    }

    /// Refreshes the hex dump, cancelling any read in flight, and waits for it.
    public func refreshHex() async {
        let task = startHexRead()
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// Cancels any hex read in flight (e.g. on disconnect).
    func cancelLoads() {
        hexTask?.cancel()
        hexTask = nil
    }

    @discardableResult
    private func startHexRead() -> Task<Void, Never> {
        hexTask?.cancel()
        let task = Task { await self.readHex() }
        hexTask = task
        return task
    }

    /// Reads `hexByteCount` bytes at the hex base (re-resolving a locked expression first) and records changed bytes.
    private func readHex() async {
        guard let session, let backend = session.backend else { return }
        let loadToken = session.beginLoading("Reading memory…")
        defer { session.endLoading(loadToken) }
        if !hexLockExpression.isEmpty,
           let eval = try? await backend.evaluateExpression(hexLockExpression, frameIndex: session.selectedFrameIndex),
           let resolved = Address(hexString: eval.value) {
            guard !Task.isCancelled else { return }
            hexBaseAddress = resolved
        }
        guard !Task.isCancelled else { return }
        do {
            let chunk = try await backend.readMemory(address: hexBaseAddress, count: hexByteCount, space: hexMemorySpace)
            guard !Task.isCancelled else { return }
            changedHexOffsets = DiffEngine.changedMemoryOffsets(previous: hexChunk, current: chunk)
            hexChunk = chunk
        } catch {
            if !Task.isCancelled { session.log(.log, "Memory read (\(hexBaseAddress.shortHex)): \(error.localizedDescription)\n") }
        }
    }

    /// Reads 128 bytes at the stack pointer.
    public func refreshStack() async {
        guard let session, let backend = session.backend else { return }
        let spName = session.architecture.stackPointerRegister
        guard let sp = RegistersStore.register(named: spName, in: session.registerValues)?.numericValue else { return }
        let spAddr = Address(sp)
        stackPointerAddress = spAddr
        stackChunk = try? await backend.readMemory(address: spAddr, count: 128, space: .virtual)
    }

    /// Fetches the memory map. Leaves state untouched if cancelled.
    func reloadRegions(using backend: any DebuggerBackend) async throws {
        let fresh = try await backend.fetchMemoryRegions()
        guard !Task.isCancelled else { return }
        regions = fresh
    }

    /// Places the hex base once per session, unless the user already chose one or locked an expression.
    func anchorHexIfNeeded() {
        guard !hasAnchoredHex && hexLockExpression.isEmpty else { return }
        if let anchor = Self.anchorAddress(stackPointer: stackPointerAddress, pc: session?.activePC, firstRegion: regions.first) {
            hexBaseAddress = anchor
            hasAnchoredHex = true
        }
    }

    func reset() {
        cancelLoads()
        regions = []
        hexChunk = nil
        changedHexOffsets = []
        hexLockExpression = ""
        hexByteCount = Self.defaultHexByteCount
        inspectorBytes = Data()
        inspectorLabel = ""
        stackChunk = nil
        stackPointerAddress = nil
        hasAnchoredHex = false
    }

    // MARK: - Pure helpers

    /// Stack pointer, else PC, else the start of the first mapped region.
    static func anchorAddress(stackPointer: Address?, pc: Address?, firstRegion: MemoryRegion?) -> Address? {
        stackPointer ?? pc ?? firstRegion?.start
    }
}
