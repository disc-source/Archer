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
    public internal(set) var hexChunk: MemoryChunk? {
        didSet { updateHexSearchMatches(keepingCurrent: true) }
    }
    public internal(set) var changedHexOffsets: Set<Int> = []
    /// First byte of the clicked 8-byte selection (from `hexChunk.address`); cleared on navigation.
    public private(set) var hexSelectedOffset: Int?
    // Hex search (over the loaded chunk)
    public private(set) var hexSearch = HexSearchQuery()
    /// Start offsets (from `hexChunk.address`) of the matches, ascending.
    public private(set) var hexSearchMatches: [Int] = []
    /// Index in `hexSearchMatches` of the match being shown.
    public private(set) var hexSearchIndex: Int?

    /// Whether the hex base was placed by the user or by the first automatic anchor.
    private var hasAnchoredHex = false

    // Value inspector
    /// What the value inspector shows; the footer re-reads it from fresh registers and memory.
    public internal(set) var inspected: InspectedValue?
    /// The bytes when the value was selected, shown when it can no longer be re-read.
    public internal(set) var inspectorBytes = Data()
    /// The width the user picked; nil picks one from the architecture.
    public internal(set) var inspectorWidth: ValueWidth?

    /// "rax" or "0x…" for the inspected value; empty when nothing is inspected.
    public var inspectorLabel: String { inspected?.label ?? "" }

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
        hexSelectedOffset = nil
        if let space { hexMemorySpace = space }
    }

    /// Locks the hex base to an expression and refreshes.
    public func lockHex(expression: String) {
        hexLockExpression = expression
        hexByteCount = Self.defaultHexByteCount
        hexSelectedOffset = nil
        requestHexRefresh()
    }

    public func setHexSpace(_ space: MemorySpace) {
        hexMemorySpace = space
        hexSelectedOffset = nil
        requestHexRefresh()
    }

    // MARK: - Hex search

    /// Searches the loaded hex chunk for `query`, showing the first match.
    public func setHexSearch(_ query: HexSearchQuery) {
        guard query != hexSearch else { return }
        hexSearch = query
        updateHexSearchMatches(keepingCurrent: false)
    }

    public func nextHexMatch() { stepHexMatch(by: 1) }

    public func previousHexMatch() { stepHexMatch(by: -1) }

    /// Length of the searched pattern in bytes (0 when there is none).
    public var hexSearchLength: Int { hexSearch.pattern?.count ?? 0 }

    /// Start offset of the match being shown.
    public var currentHexMatchOffset: Int? {
        hexSearchIndex.flatMap { hexSearchMatches.indices.contains($0) ? hexSearchMatches[$0] : nil }
    }

    private func stepHexMatch(by delta: Int) {
        guard !hexSearchMatches.isEmpty else { return }
        let count = hexSearchMatches.count
        hexSearchIndex = ((hexSearchIndex ?? (delta > 0 ? -1 : 0)) + delta + count) % count
    }

    /// Re-runs the search. After a refresh (`keepingCurrent`) the shown match stays put where it still exists.
    private func updateHexSearchMatches(keepingCurrent: Bool) {
        let previousOffset = keepingCurrent ? currentHexMatchOffset : nil
        guard let chunk = hexChunk, let pattern = hexSearch.pattern else {
            hexSearchMatches = []
            hexSearchIndex = nil
            return
        }
        let matches = HexSearch.matches(of: pattern, in: chunk, ignoringCase: hexSearch.ignoresCase)
        hexSearchMatches = matches
        if matches.isEmpty {
            hexSearchIndex = nil
        } else if let previousOffset, let kept = matches.firstIndex(of: previousOffset) {
            hexSearchIndex = kept
        } else {
            hexSearchIndex = 0
        }
    }

    /// Selects the 8 bytes at `offset` in the hex dump and sends them to the value inspector.
    public func selectHexByte(at offset: Int) {
        guard let chunk = hexChunk, let inspection = HexGridSelection.inspection(of: chunk, at: offset) else { return }
        hexSelectedOffset = offset
        inspect(.memory(chunk.address.adding(Int64(offset)), chunk.space), bytes: inspection.bytes)
    }

    public func inspect(_ value: InspectedValue, bytes: Data) {
        inspected = value
        inspectorBytes = bytes
    }

    /// Clears the value inspector (and the hex selection that fed it), so the footer shows the PC again.
    public func clearInspection() {
        inspected = nil
        inspectorBytes = Data()
        hexSelectedOffset = nil
    }

    public func setInspectorWidth(_ width: ValueWidth?) {
        inspectorWidth = width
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
            if !Task.isCancelled { session.report("Memory read (\(hexBaseAddress.shortHex)): \(error.localizedDescription)") }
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
        hexSelectedOffset = nil
        changedHexOffsets = []
        hexLockExpression = ""
        hexByteCount = Self.defaultHexByteCount
        hexSearch = HexSearchQuery()
        hexSearchMatches = []
        hexSearchIndex = nil
        inspected = nil
        inspectorBytes = Data()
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
