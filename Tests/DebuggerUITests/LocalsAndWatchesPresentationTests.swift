import XCTest
import DebuggerCore
@testable import DebuggerUI

final class LocalsAndWatchesPresentationTests: XCTestCase {
    func testRowModelExpandabilityAndChildren() {
        let unfetched = VariableNode(id: "p", name: "ptr", typeName: "struct s *", value: "0x1000", childCount: 3)
        let leaf = VariableNode(id: "i", name: "i", typeName: "int", value: "1")
        let fetched = VariableNode(
            id: "s", name: "s", typeName: "struct s", value: "{...}", childCount: 1,
            children: [VariableNode(id: "s.a", name: "a", typeName: "int", value: "2")]
        )

        let u = VariableRowModel(node: unfetched, changedNames: [])
        XCTAssertTrue(u.canExpand)
        XCTAssertNil(u.children)

        let l = VariableRowModel(node: leaf, changedNames: [])
        XCTAssertFalse(l.canExpand)
        XCTAssertNil(l.children)

        let f = VariableRowModel(node: fetched, changedNames: [])
        XCTAssertFalse(f.canExpand)
        XCTAssertEqual(f.children?.map(\.name), ["a"])
    }

    func testRowModelChangedAppliesRecursively() {
        let node = VariableNode(
            id: "s", name: "s", typeName: "struct s", value: "{...}", childCount: 2,
            children: [
                VariableNode(id: "s.a", name: "a", typeName: "int", value: "2"),
                VariableNode(id: "s.b", name: "b", typeName: "int", value: "3")
            ]
        )
        let row = VariableRowModel(node: node, changedNames: ["b"])
        XCTAssertFalse(row.isChanged)
        XCTAssertEqual(row.children?.map(\.isChanged), [false, true])
    }

    func testPanelModelMake() {
        let eval = EvaluationState(result: EvalResult(expression: "x", value: "1"), failed: false)
        let model = LocalsAndWatchesPanelModel.make(
            locals: [VariableNode(id: "l", name: "l", typeName: "int", value: "0")],
            watches: [VariableNode(id: "w", name: "w", typeName: "int", value: "9")],
            changedNames: ["w"],
            isPaused: true,
            evaluation: eval
        )
        XCTAssertEqual(model.locals.map(\.name), ["l"])
        XCTAssertEqual(model.watches.map(\.isChanged), [true])
        XCTAssertTrue(model.canEvaluate)
        XCTAssertEqual(model.evaluation, eval)

        let running = LocalsAndWatchesPanelModel.make(locals: [], watches: [], changedNames: [], isPaused: false, evaluation: .idle)
        XCTAssertFalse(running.canEvaluate)
    }
}
