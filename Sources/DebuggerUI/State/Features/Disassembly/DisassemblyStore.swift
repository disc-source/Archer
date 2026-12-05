import Foundation
import Observation
import DebuggerCore

/// Disassembly listing with branch arrows, its display settings, and the selection / token highlight.
@Observable
@MainActor
public final class DisassemblyStore {
    static let savedColumnsKey = "dev.sahayaraj.gdb-ui.visibleDisassemblyColumns"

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

    @ObservationIgnored weak var session: (any DebugSession)?
    @ObservationIgnored private let defaults: UserDefaults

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
        Task { await refresh(around: focusAddress) }
    }

    public func toggleMixedMode() {
        setMode(mode == .mixedSourceAndAssembly ? .assemblyOnly : .mixedSourceAndAssembly)
    }

    public func setSyntax(_ syntax: DisassemblySyntax) {
        self.syntax = syntax
        session?.runBackendAction { backend in
            try await backend.setDisassemblySyntax(syntax)
            await self.refresh(around: self.focusAddress)
        }
    }

    public func toggleRelated() {
        includeRelated.toggle()
        Task { await refresh(around: focusAddress) }
    }

    public func highlight(token: String?) {
        highlightedToken = token
    }

    // MARK: - Loading

    /// Disassembles a window around `address` (wider when including related code).
    public func refresh(around address: Address?) async {
        guard let session, let backend = session.backend, let addr = address else { return }
        let loadToken = session.beginLoading("Disassembling…")
        defer { session.endLoading(loadToken) }
        let before: UInt64 = includeRelated ? 128 : 64
        let after: UInt64 = includeRelated ? 384 : 192
        let range = DisassemblyRange.aroundAddress(addr, bytesBefore: before, bytesAfter: after)
        do {
            let primaryItems = try await backend.disassemble(range: range, mode: mode)
            await apply(primaryItems: primaryItems)
        } catch {
            session.log(.log, "Disassembly error: \(error.localizedDescription)\n")
        }
    }

    /// Disassembles the code generated from a source file and selects the instruction for `line`.
    func showSourceFile(path: String, line: Int?) async {
        guard let backend = session?.backend else { return }
        let limit = includeRelated ? 256 : 128
        guard let loaded = try? await backend.disassemble(
            range: .sourceFile(path: path, line: max(1, line ?? 1), instructionLimit: limit),
            mode: mode
        ), !loaded.isEmpty else { return }

        await apply(primaryItems: loaded)
        if let anchor = DisassemblyItemQueries.anchorInstruction(forSourceLine: line, in: items) {
            selectedAddress = anchor.address
        }
    }

    /// Shows `primaryItems` immediately, then (when including related code) merges in short
    /// listings around up to four out-of-range branch targets.
    private func apply(primaryItems: [DisassemblyItem]) async {
        guard let session, let backend = session.backend else { return }

        items = primaryItems
        branchArrows = analyze(primaryItems)

        guard includeRelated, !primaryItems.isEmpty, !Task.isCancelled else { return }
        let missingTargets = DisassemblyItemQueries.missingBranchTargets(arrows: branchArrows, loaded: primaryItems)
        guard !missingTargets.isEmpty else { return }

        var blocks: [[DisassemblyItem]] = [primaryItems]
        for target in missingTargets {
            if Task.isCancelled { return }
            let targetRange = DisassemblyRange.aroundAddress(target, bytesBefore: 0, bytesAfter: 160)
            if let extra = try? await backend.disassemble(range: targetRange, mode: mode), !extra.isEmpty {
                blocks.append(extra)
            }
        }
        guard !Task.isCancelled, blocks.count > 1 else { return }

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

    func reset() {
        selectedAddress = nil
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
