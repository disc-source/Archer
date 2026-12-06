import Foundation
import DebuggerCore

/// Display-ready data for one symbol-table row.
public struct SymbolRowModel: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let kind: SymbolKind
    /// "F" (function) or "V" (variable).
    public let kindBadge: String
    public let addressText: String
    /// "44 B", "4 KiB", or "—" when unknown.
    public let sizeText: String
    /// "mmu.c:14" from debug info, else "section · module".
    public let locationText: String
    public let address: Address
    public let size: UInt64?
    /// Full source path, when debug info has one.
    public let file: String?
    public let line: Int?
    public let isGlobal: Bool

    /// Sort keys for the table columns.
    public var addressValue: UInt64 { address.rawValue }
    public var sizeValue: UInt64 { size ?? 0 }

    public init(symbol: SymbolInfo) {
        id = symbol.id
        name = symbol.name
        kind = symbol.kind
        kindBadge = symbol.kind == .function ? "F" : "V"
        addressText = symbol.address.shortHex
        sizeText = symbol.size.map { MemoryRangeDraft.sizeText($0) } ?? "—"
        locationText = Self.locationText(for: symbol)
        address = symbol.address
        size = symbol.size
        file = symbol.file
        line = symbol.line
        isGlobal = symbol.isGlobal
    }

    static func locationText(for symbol: SymbolInfo) -> String {
        if let file = symbol.file {
            let base = (file as NSString).lastPathComponent
            return symbol.line.map { "\(base):\($0)" } ?? base
        }
        return [symbol.section, symbol.module].compactMap { $0 }.joined(separator: " · ")
    }

    /// Whether `address` lies inside the symbol (needs a known size).
    public func contains(_ address: Address) -> Bool {
        guard let size, size > 0, address >= self.address else { return false }
        return address.rawValue - self.address.rawValue < size
    }

    /// The default action: functions disassemble, variables open in the hex dump.
    public var primaryAction: SymbolsPanelAction {
        kind == .function ? disassembleAction : showHexAction
    }

    public var disassembleAction: SymbolsPanelAction {
        .disassemble(name: name, start: address, size: size)
    }

    /// Shows the symbol's bytes, clamped to 256 B … 64 KiB.
    public var showHexAction: SymbolsPanelAction {
        .showHex(address: address, count: Int(min(max(size ?? 0, 256), 64 * 1024)))
    }

    /// Opens the source line, when debug info has one.
    public var openSourceAction: SymbolsPanelAction? {
        file.map { .openSource(path: $0, line: line) }
    }
}

/// Complete input for the symbols panel view.
public struct SymbolsPanelModel: Hashable, Sendable {
    /// Sorted by address.
    public let rows: [SymbolRowModel]
    public let isLoading: Bool
    /// Shown in place of the table when there are no rows.
    public let emptyMessage: String?
    /// Load failure, shown beside the count.
    public let errorText: String?
    /// "1,234 symbols".
    public let countText: String

    public static let empty = SymbolsPanelModel.make(symbols: [], isStale: true, isLoading: false, loadError: nil)

    public init(rows: [SymbolRowModel], isLoading: Bool, emptyMessage: String?, errorText: String?, countText: String) {
        self.rows = rows
        self.isLoading = isLoading
        self.emptyMessage = emptyMessage
        self.errorText = errorText
        self.countText = countText
    }

    public static func make(symbols: [SymbolInfo], isStale: Bool, isLoading: Bool, loadError: String?) -> SymbolsPanelModel {
        let rows = symbols.map(SymbolRowModel.init(symbol:))
        let emptyMessage: String?
        if !rows.isEmpty {
            emptyMessage = nil
        } else if isLoading {
            emptyMessage = "Loading symbols…"
        } else if let loadError {
            emptyMessage = "Could not load symbols: \(loadError)"
        } else if isStale {
            emptyMessage = "Symbols load once the target is paused."
        } else {
            emptyMessage = "No symbols. Load a symbol file with the Symbols toolbar button."
        }
        return SymbolsPanelModel(
            rows: rows,
            isLoading: isLoading,
            emptyMessage: emptyMessage,
            errorText: rows.isEmpty ? nil : loadError,
            countText: countText(rows.count)
        )
    }

    static func countText(_ count: Int) -> String {
        let formatted = count.formatted(.number.grouping(.automatic).locale(Locale(identifier: "en_US")))
        return count == 1 ? "1 symbol" : "\(formatted) symbols"
    }
}

/// Which kinds of symbols the table shows.
public enum SymbolKindFilter: String, CaseIterable, Hashable, Sendable, Identifiable {
    case all = "All"
    case functions = "Functions"
    case variables = "Variables"

    public var id: String { rawValue }

    public func includes(_ kind: SymbolKind) -> Bool {
        switch self {
        case .all: true
        case .functions: kind == .function
        case .variables: kind == .variable
        }
    }
}

/// Outcome of the search field over the symbol rows.
public struct SymbolSearchResult: Hashable, Sendable {
    /// Rows to show, in input order.
    public let rows: [SymbolRowModel]
    /// Status beside the field; nil when there is nothing to say.
    public let statusText: String?
    public let isFailure: Bool

    /// A query starting with `0x` (GDB / LLDB spellings such as `0xffff`8000_0010` included) looks up
    /// the symbol at that address, like `info symbol`: the one containing it, else the nearest one
    /// before it. Anything else matches names, case-insensitively. `rows` must be sorted by address.
    public static func search(_ query: String, kind: SymbolKindFilter, in rows: [SymbolRowModel]) -> SymbolSearchResult {
        let candidates = kind == .all ? rows : rows.filter { kind.includes($0.kind) }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return SymbolSearchResult(rows: candidates, statusText: nil, isFailure: false)
        }
        if trimmed.lowercased().hasPrefix("0x") {
            return addressSearch(trimmed, in: candidates)
        }
        let matches = candidates.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
        return SymbolSearchResult(
            rows: matches,
            statusText: matches.isEmpty ? "No matching symbols" : nil,
            isFailure: matches.isEmpty
        )
    }

    private static func addressSearch(_ query: String, in rows: [SymbolRowModel]) -> SymbolSearchResult {
        guard let address = Address(hexString: query.filter { $0 != "_" && $0 != "`" && $0 != "'" }) else {
            return SymbolSearchResult(rows: [], statusText: "Not a hex address", isFailure: true)
        }
        // Last row starting at or before the address; prefer one that contains it.
        let before = rows.filter { $0.address <= address }
        guard let row = before.last(where: { $0.contains(address) }) ?? before.last else {
            return SymbolSearchResult(rows: [], statusText: "No symbol at or before \(address.shortHex)", isFailure: true)
        }
        let label = symbolicate(address, in: row)
        return SymbolSearchResult(
            rows: [row],
            statusText: row.contains(address) || row.size == nil ? label : "Nearest: \(label)",
            isFailure: false
        )
    }

    /// "name" or "name+0x1c".
    static func symbolicate(_ address: Address, in row: SymbolRowModel) -> String {
        let offset = address.rawValue &- row.address.rawValue
        return offset == 0 ? row.name : "\(row.name)+0x\(String(offset, radix: 16))"
    }
}

/// User intents emitted by the symbols panel.
public enum SymbolsPanelAction: Hashable, Sendable {
    /// Disassemble the symbol: the whole of it when the size is known, else around its start.
    case disassemble(name: String, start: Address, size: UInt64?)
    /// Show `count` bytes from `address` in the hex dump.
    case showHex(address: Address, count: Int)
    case openSource(path: String, line: Int?)
    case toggleBreakpoint(Address)
    /// Refetch the symbol table.
    case reload
}
