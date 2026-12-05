import Foundation
import DebuggerCore

/// Display-ready data for one variable (local or watch), recursively.
public struct VariableRowModel: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let value: String
    public let typeName: String
    public let isChanged: Bool
    public let childCount: Int
    /// True when the backend reports children that have not been fetched yet.
    public let canExpand: Bool
    /// nil = leaf / not yet loaded (no disclosure triangle), non-nil = expandable in the outline.
    public let children: [VariableRowModel]?

    public init(
        id: String,
        name: String,
        value: String,
        typeName: String,
        isChanged: Bool = false,
        childCount: Int = 0,
        canExpand: Bool = false,
        children: [VariableRowModel]? = nil
    ) {
        self.id = id
        self.name = name
        self.value = value
        self.typeName = typeName
        self.isChanged = isChanged
        self.childCount = childCount
        self.canExpand = canExpand
        self.children = children
    }

    public init(node: VariableNode, changedNames: Set<String>) {
        self.init(
            id: node.id,
            name: node.name,
            value: node.value,
            typeName: node.typeName,
            isChanged: changedNames.contains(node.name),
            childCount: node.childCount,
            canExpand: node.childCount > 0 && node.children == nil,
            children: node.children?.map { VariableRowModel(node: $0, changedNames: changedNames) }
        )
    }
}

/// Result display for the "Evaluate Expression" section.
public struct EvaluationState: Hashable, Sendable {
    public var result: EvalResult?
    public var failed: Bool

    public static let idle = EvaluationState(result: nil, failed: false)

    public init(result: EvalResult?, failed: Bool) {
        self.result = result
        self.failed = failed
    }
}

/// Complete input for the locals & watches panel view.
public struct LocalsAndWatchesPanelModel: Hashable, Sendable {
    public let locals: [VariableRowModel]
    public let watches: [VariableRowModel]
    /// Expression evaluation is only possible while the target is paused.
    public let canEvaluate: Bool
    public let evaluation: EvaluationState

    public static let empty = LocalsAndWatchesPanelModel(locals: [], watches: [], canEvaluate: false, evaluation: .idle)

    public init(locals: [VariableRowModel], watches: [VariableRowModel], canEvaluate: Bool, evaluation: EvaluationState) {
        self.locals = locals
        self.watches = watches
        self.canEvaluate = canEvaluate
        self.evaluation = evaluation
    }

    public static func make(
        locals: [VariableNode],
        watches: [VariableNode],
        changedNames: Set<String>,
        isPaused: Bool,
        evaluation: EvaluationState
    ) -> LocalsAndWatchesPanelModel {
        LocalsAndWatchesPanelModel(
            locals: locals.map { VariableRowModel(node: $0, changedNames: changedNames) },
            watches: watches.map { VariableRowModel(node: $0, changedNames: changedNames) },
            canEvaluate: isPaused,
            evaluation: evaluation
        )
    }
}

/// User intents emitted by the locals & watches panel.
public enum LocalsAndWatchesPanelAction: Hashable, Sendable {
    case expand(id: String)
    case addWatch(expression: String)
    case removeWatch(id: String)
    case evaluate(expression: String)
}
