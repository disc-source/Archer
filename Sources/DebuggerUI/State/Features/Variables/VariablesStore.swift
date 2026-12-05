import Foundation
import Observation
import DebuggerCore

/// Locals of the selected frame, user watches, and expression evaluation (hover, watches).
@Observable
@MainActor
public final class VariablesStore {
    public internal(set) var locals: [VariableNode] = []
    public internal(set) var watches: [VariableNode] = []
    /// Locals / watches whose value changed in the last refresh.
    public internal(set) var changedNames: Set<String> = []

    @ObservationIgnored weak var session: (any DebugSession)?

    init() {}

    public func addWatch(expression: String) {
        let trimmed = expression.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let session else { return }
        session.runBackendAction { backend in
            let node = try await backend.createWatch(expression: trimmed, frameIndex: session.selectedFrameIndex)
            self.watches.append(node)
        }
    }

    public func removeWatch(id: String) {
        watches.removeAll { $0.id == id }
    }

    /// Loads a variable's children into whichever tree holds it.
    public func expand(id: String) {
        session?.runBackendAction { backend in
            let children = try await backend.expandVariable(id: id)
            self.locals = VariableTree.replacingChildren(in: self.locals, targetID: id, children: children)
            self.watches = VariableTree.replacingChildren(in: self.watches, targetID: id, children: children)
        }
    }

    /// Evaluates a source-code expression for the hover bubble in the Source panel.
    /// Also queries `&expr` (memory address) and, for pointers, `*expr` (value stored at that address) when supported.
    /// Returns nil when the target isn't paused or the debugger can't evaluate the expression.
    public func evaluateHover(expression: String) async -> EvalResult? {
        guard let session, session.status.isPaused, let backend = session.backend else { return nil }
        let frameIndex = session.selectedFrameIndex

        var value: String?
        var typeName: String?

        // Fast path: reuse value & type from the active frame's locals snapshot for simple identifiers.
        if HoverEvaluation.isSimpleIdentifier(expression),
           let local = locals.first(where: { $0.name == expression }) {
            let trimmedVal = local.value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedVal.isEmpty {
                value = trimmedVal
                typeName = local.typeName.isEmpty ? nil : local.typeName
            }
        }

        if value == nil {
            guard let result = try? await backend.evaluateExpression(expression, frameIndex: frameIndex) else {
                return nil
            }
            let trimmed = result.value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !HoverEvaluation.isEvaluationError(trimmed) else { return nil }
            value = trimmed
            typeName = (result.typeName?.isEmpty == false && result.typeName != "register") ? result.typeName : nil
        }

        guard let resolvedValue = value else { return nil }

        // Query variable's memory address (`&expr`) if the backend/target supports it.
        var varAddress: String? = nil
        if let addrRes = try? await backend.evaluateExpression("&(\(expression))", frameIndex: frameIndex) {
            let rawAddr = addrRes.value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !rawAddr.isEmpty, !HoverEvaluation.isEvaluationError(rawAddr) {
                varAddress = HoverEvaluation.firstHexAddress(in: rawAddr)
            }
        }

        // If the value is a non-null pointer address, also query the value stored at that address (`*expr`).
        var derefValue: String? = nil
        if HoverEvaluation.mayBePointer(typeName: typeName),
           let ptrHex = HoverEvaluation.leadingHexAddress(in: resolvedValue),
           let parsedAddr = Address(hexString: ptrHex),
           parsedAddr.rawValue != 0,
           let derefRes = try? await backend.evaluateExpression("*(\(expression))", frameIndex: frameIndex) {
            let trimmedDeref = derefRes.value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedDeref.isEmpty, !HoverEvaluation.isEvaluationError(trimmedDeref) {
                derefValue = trimmedDeref
            }
        }

        return EvalResult(
            expression: expression,
            value: resolvedValue,
            typeName: typeName,
            address: varAddress,
            dereferencedValue: derefValue
        )
    }

    // MARK: - Session refresh

    /// Fetches the frame's locals. With `trackChanges`, records which values changed.
    /// Leaves state untouched if cancelled.
    func reloadLocals(using backend: any DebuggerBackend, threadID: String?, frameIndex: Int, trackChanges: Bool) async throws {
        let fresh = try await backend.fetchLocals(threadID: threadID, frameIndex: frameIndex)
        guard !Task.isCancelled else { return }
        if trackChanges {
            changedNames = DiffEngine.changedVariables(previous: locals, current: fresh)
        }
        locals = fresh
    }

    /// Updates watch values, via backend variable deltas when available, else by re-evaluating
    /// each watch. Changed watches are added to `changedNames`. Stops early if cancelled.
    func refreshWatches(using backend: any DebuggerBackend, frameIndex: Int) async {
        guard !watches.isEmpty else { return }
        if let deltas = try? await backend.updateVariables(), !deltas.isEmpty {
            let deltaMap = Dictionary(uniqueKeysWithValues: deltas.map { ($0.id, $0.newValue) })
            watches = VariableTree.applyingDeltas(to: watches, deltas: deltaMap)
            for delta in deltas {
                if let w = watches.first(where: { $0.id == delta.id }) {
                    changedNames.insert(w.name)
                }
            }
        } else {
            var updated = watches
            for idx in updated.indices {
                guard !Task.isCancelled else { return }
                if let eval = try? await backend.evaluateExpression(updated[idx].expression, frameIndex: frameIndex),
                   updated[idx].value != eval.value {
                    changedNames.insert(updated[idx].name)
                    updated[idx].value = eval.value
                }
            }
            watches = updated
        }
    }

    func reset() {
        locals = []
        watches = []
        changedNames = []
    }
}
