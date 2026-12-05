import Foundation
import Observation
import DebuggerCore

/// The target's breakpoint list and the edits made from the Breakpoints panel and canvases.
@Observable
@MainActor
public final class BreakpointsStore {
    public internal(set) var items: [Breakpoint] = []

    @ObservationIgnored weak var session: (any DebugSession)?

    init() {}

    /// Removes the breakpoint at `file:line`, or adds one (hardware when supported).
    public func toggle(file: String, line: Int) {
        if let existing = Self.breakpoint(in: items, file: file, line: line) {
            remove(id: existing.id)
        } else {
            add(BreakpointSpec(kind: preferredKind, location: "\(file):\(line)"))
        }
    }

    /// Removes the breakpoint at `address`, or adds one (hardware when supported).
    public func toggle(address: Address) {
        if let existing = Self.breakpoint(in: items, address: address) {
            remove(id: existing.id)
        } else {
            add(BreakpointSpec(kind: preferredKind, location: "*\(address.shortHex)"))
        }
    }

    public func add(_ spec: BreakpointSpec) {
        mutate { _ = try await $0.addBreakpoint(spec) }
    }

    public func remove(id: String) {
        mutate { try await $0.removeBreakpoint(id: id) }
    }

    public func setEnabled(id: String, enabled: Bool) {
        mutate { try await $0.setBreakpointEnabled(id: id, enabled: enabled) }
    }

    /// Blank conditions clear the condition.
    public func setCondition(id: String, condition: String?) {
        let normalized = Self.normalizedCondition(condition)
        mutate { try await $0.setBreakpointCondition(id: id, condition: normalized) }
    }

    private var preferredKind: BreakpointKind {
        Self.preferredKind(for: session?.capabilities ?? [])
    }

    /// Runs an edit, then reloads the list from the backend.
    private func mutate(_ edit: @escaping @MainActor (any DebuggerBackend) async throws -> Void) {
        session?.runBackendAction { backend in
            try await edit(backend)
            self.items = try await backend.listBreakpoints()
        }
    }

    // MARK: - Pure helpers

    static func preferredKind(for capabilities: BackendCapabilities) -> BreakpointKind {
        capabilities.contains(.hardwareBreakpoints) ? .hardware : .software
    }

    static func breakpoint(in items: [Breakpoint], file: String, line: Int) -> Breakpoint? {
        items.first { $0.location?.matches(filePath: file) == true && $0.location?.line == line }
    }

    static func breakpoint(in items: [Breakpoint], address: Address) -> Breakpoint? {
        items.first { $0.address == address }
    }

    static func normalizedCondition(_ condition: String?) -> String? {
        let trimmed = condition?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (trimmed?.isEmpty == true) ? nil : trimmed
    }
}
