import Foundation
import Observation
import DebuggerCore

/// Disassembly listing with branch arrows, its display settings, and the selection / token highlight.
@Observable
@MainActor
public final class DisassemblyStore {
    static let savedColumnsKey = "dev.sahayaraj.archer.visibleDisassemblyColumns"

    public internal(set) var items: [DisassemblyItem] = []
    public internal(set) var branchArrows: [BranchArrow] = []
    public internal(set) var selectedAddress: Address?
    /// Operand / register token highlighted across disassembly, registers and the value inspector.
    public internal(set) var highlightedToken: String?

    public private(set) var mode: DisassemblyMode = .assemblyOnly
    public private(set) var syntax: DisassemblySyntax = .intel
    public private(set) var visibleColumns: Set<DisassemblyColumn>
    /// Also load disassembly around branch / call targets outside the primary range.
    public private(set) var includeRelated = true
    /// The whole region being listed; nil when the listing is a window around an address.
    public private(set) var section: DisassemblySection?

    @ObservationIgnored weak var session: (any DebugSession)?
    @ObservationIgnored private let defaults: UserDefaults
    /// The load in flight; a newer load cancels it so the latest request always wins.
    @ObservationIgnored private var loadTask: Task<Void, Never>?

    init(defaults: UserDefaults) {
        self.defaults = defaults
        self.visibleColumns = Self.restoredColumns(from: defaults.data(forKey: Self.savedColumnsKey))
    }

    /// The selection, else the program counter.
    var focusAddress: Address? { selectedAddress ?? session?.activePC }

    // MARK: - Columns

    public func isColumnVisible(_ column: DisassemblyColumn) -> Bool {
        visibleColumns.contains(column)
    }

    /// Hiding the last visible column is ignored so the view is never empty.
    public func setColumn(_ column: DisassemblyColumn, visible: Bool) {
        visibleColumns = Self.settingColumn(column, visible: visible, in: visibleColumns)
        persistColumns()
    }

    public func toggleColumn(_ column: DisassemblyColumn) {
        setColumn(column, visible: !visibleColumns.contains(column))
    }

    public func showAllColumns() {
        visibleColumns = Set(DisassemblyColumn.allCases)
        persistColumns()
    }

    public func resetColumns() {
        visibleColumns = DisassemblyColumn.defaultVisible
        persistColumns()
    }

    private func persistColumns() {
        let ordered = DisassemblyColumn.orderedVisible(from: visibleColumns)
        if let data = try? JSONEncoder().encode(ordered) {
            defaults.set(data, forKey: Self.savedColumnsKey)
        }
    }

    // MARK: - Display settings

    public func setMode(_ mode: DisassemblyMode) {
        self.mode = mode
        requestReload()
    }

    public func setSyntax(_ syntax: DisassemblySyntax) {
        self.syntax = syntax
        session?.runBackendAction { backend in
            try await backend.setDisassemblySyntax(syntax)
            await self.reload()
        }
    }

    public func toggleRelated() {
        includeRelated.toggle()
        requestReload()
    }

    public func highlight(token: String?) {
        highlightedToken = token
    }

    // MARK: - Loading

    /// Starts a refresh around `address` without waiting for it, cancelling any load in flight.
    public func requestRefresh(around address: Address?) {
        startLoad { await self.load(around: address) }
    }

    /// Refreshes around `address`, cancelling any load in flight, and waits for it.
    public func refresh(around address: Address?) async {
        await awaitLoad(startLoad { await self.load(around: address) })
    }

    /// Lists every instruction of `section`, replacing the listing. Later loads around an
    /// address (a stop, a jump elsewhere) leave the section.
    public func requestSection(_ section: DisassemblySection) {
        self.section = section
        startLoad { await self.loadSection(section) }
    }

    /// Starts reloading the current listing: the section if one is shown, else around the focus.
    public func requestReload() {
        if let section {
            requestSection(section)
        } else {
            requestRefresh(around: focusAddress)
        }
    }

    /// Reloads the current listing and waits for it.
    public func reload() async {
        if let section {
            await awaitLoad(startLoad { await self.loadSection(section) })
        } else {
            await refresh(around: focusAddress)
        }
    }

    /// Disassembles the code generated from a source file and selects the instruction for `line`.
    func showSourceFile(path: String, line: Int?) async {
        await awaitLoad(startLoad { await self.loadSourceFile(path: path, line: line) })
    }

    /// Cancels any load in flight (e.g. on disconnect).
    func cancelLoads() {
        loadTask?.cancel()
        loadTask = nil
    }

    @discardableResult
    private func startLoad(_ work: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        loadTask?.cancel()
        let task = Task { await work() }
        loadTask = task
        return task
    }

    /// Waits for `task`, cancelling it if the caller is cancelled (e.g. a superseded `refreshAll`).
    private func awaitLoad(_ task: Task<Void, Never>) async {
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// Disassembles a window around `address` (wider when including related code).
    private func load(around address: Address?) async {
        section = nil
        guard let session, let backend = session.backend, let addr = address else { return }
        let loadToken = session.beginLoading("Disassembling…")
        defer { session.endLoading(loadToken) }
        let before: UInt64 = includeRelated ? 128 : 64
        let after: UInt64 = includeRelated ? 384 : 192
        let range = DisassemblyRange.aroundAddress(addr, bytesBefore: before, bytesAfter: after)
        do {
            let primaryItems = try await backend.disassemble(range: range, mode: mode)
            guard !Task.isCancelled else { return }
            await apply(primaryItems: primaryItems)
        } catch {
            if !Task.isCancelled { session.report("Disassembly error: \(error.localizedDescription)") }
        }
    }

    private func loadSourceFile(path: String, line: Int?) async {
        section = nil
        guard let backend = session?.backend else { return }
        let limit = includeRelated ? 256 : 128
        guard let loaded = try? await backend.disassemble(
            range: .sourceFile(path: path, line: max(1, line ?? 1), instructionLimit: limit),
            mode: mode
        ), !loaded.isEmpty, !Task.isCancelled else { return }

        await apply(primaryItems: loaded)
        if let anchor = DisassemblyItemQueries.anchorInstruction(forSourceLine: line, in: items) {
            selectedAddress = anchor.address
        }
    }

    /// The whole section, without related-code merging: branch targets inside it are already
    /// listed, and ones outside belong to other regions.
    private func loadSection(_ section: DisassemblySection) async {
        guard let session, let backend = session.backend else { return }
        let loadToken = session.beginLoading("Disassembling \(section.name)…")
        defer { session.endLoading(loadToken) }
        do {
            let loaded = try await backend.disassemble(range: .addressRange(start: section.start, end: section.end), mode: mode)
            guard !Task.isCancelled else { return }
            items = loaded
            branchArrows = analyze(loaded)
        } catch {
            if !Task.isCancelled { session.report("Disassembly error (\(section.name)): \(error.localizedDescription)") }
        }
    }

    /// Shows `primaryItems`, merged (when including related code) with short listings around up
    /// to four out-of-range branch targets. The listing is published once, so a step does not
    /// flash the bare window before the merged one.
    private func apply(primaryItems: [DisassemblyItem]) async {
        guard let session, let backend = session.backend else { return }

        let primaryArrows = analyze(primaryItems)
        let publishPrimary = {
            self.items = primaryItems
            self.branchArrows = primaryArrows
        }

        guard includeRelated, !primaryItems.isEmpty, !Task.isCancelled else { return publishPrimary() }
        let missingTargets = DisassemblyItemQueries.missingBranchTargets(arrows: primaryArrows, loaded: primaryItems)
        guard !missingTargets.isEmpty else { return publishPrimary() }

        var blocks: [[DisassemblyItem]] = [primaryItems]
        for target in missingTargets {
            if Task.isCancelled { return }
            let targetRange = DisassemblyRange.aroundAddress(target, bytesBefore: 0, bytesAfter: 160)
            if let extra = try? await backend.disassemble(range: targetRange, mode: mode), !extra.isEmpty {
                blocks.append(extra)
            }
        }
        guard !Task.isCancelled else { return }
        guard blocks.count > 1 else { return publishPrimary() }

        let merged = DisassemblyItemQueries.merge(blocks)
        items = merged
        branchArrows = analyze(merged)
    }

    private func analyze(_ items: [DisassemblyItem]) -> [BranchArrow] {
        BranchAnalyzer.analyze(
            items: items,
            architecture: session?.architecture ?? .unknown,
            activePC: session?.activePC,
            registers: session?.registerValues ?? []
        )
    }

    /// Clears the listing for a new session whose backend was told to use `syntax`.
    func reset(syntax: DisassemblySyntax) {
        self.syntax = syntax
        cancelLoads()
        selectedAddress = nil
        section = nil
        highlightedToken = nil
        items = []
        branchArrows = []
    }

    // MARK: - Pure helpers

    static func restoredColumns(from data: Data?) -> Set<DisassemblyColumn> {
        guard let data, let decoded = try? JSONDecoder().decode([DisassemblyColumn].self, from: data) else {
            return DisassemblyColumn.defaultVisible
        }
        let valid = Set(decoded)
        return valid.isEmpty ? DisassemblyColumn.defaultVisible : valid
    }

    static func settingColumn(_ column: DisassemblyColumn, visible: Bool, in columns: Set<DisassemblyColumn>) -> Set<DisassemblyColumn> {
        var result = columns
        if visible {
            result.insert(column)
        } else if result.count > 1 || !result.contains(column) {
            result.remove(column)
        }
        return result
    }
}
