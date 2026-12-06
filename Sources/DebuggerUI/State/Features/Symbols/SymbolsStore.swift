import Foundation
import Observation
import DebuggerCore

/// The target's symbol table, loaded once while the Symbols panel is visible and kept until
/// symbols change (a symbol file is loaded, or the session reconnects). Stepping never reloads it.
@Observable
@MainActor
public final class SymbolsStore {
    /// Sorted by address.
    public private(set) var symbols: [SymbolInfo] = []
    /// Set when the table must be (re)fetched the next time the panel is visible.
    public private(set) var isStale = true
    public private(set) var isLoading = false
    public private(set) var loadError: String?

    init() {}

    /// Fetches the table. Leaves state untouched if cancelled.
    func reload(using backend: any DebuggerBackend) async throws {
        isLoading = true
        defer { isLoading = false }
        do {
            let fresh = try await backend.fetchSymbols()
            guard !Task.isCancelled else { return }
            symbols = fresh.sorted { $0.address < $1.address }
            loadError = nil
            isStale = false
        } catch {
            guard !Task.isCancelled else { return }
            loadError = error.localizedDescription
            isStale = false
            throw error
        }
    }

    /// Marks the table for reloading, keeping what is shown until then.
    func invalidate() {
        isStale = true
    }

    func reset() {
        symbols = []
        isStale = true
        isLoading = false
        loadError = nil
    }
}
