import XCTest
import DebuggerCore
@testable import DebuggerUI

final class CallStackAndCoresPresentationTests: XCTestCase {
    func testThreadRowDetailRequiresFunctionAndPC() {
        let full = ThreadRowModel(thread: ThreadInfo(
            id: "1", name: "CPU#0", targetID: "t1", state: "stopped",
            pc: Address(0x1000), functionName: "do_idle", isCurrent: true))
        XCTAssertEqual(full.detail, "do_idle · \(Address(0x1000).shortHex)")
        XCTAssertTrue(full.isCurrent)

        let noPC = ThreadRowModel(thread: ThreadInfo(id: "2", name: "CPU#1", targetID: "t2", state: "stopped", functionName: "f"))
        XCTAssertNil(noPC.detail)

        let noFn = ThreadRowModel(thread: ThreadInfo(id: "3", name: "CPU#2", targetID: "t3", state: "stopped", pc: Address(0x2000)))
        XCTAssertNil(noFn.detail)
    }

    func testFrameRowSelectionAndLocation() {
        let frames = [
            StackFrame(level: 0, address: Address(0x4000), functionName: "leaf",
                       location: SourceLocation(file: "src/kernel/idle.c", line: 262)),
            StackFrame(level: 1, address: Address(0x5000), functionName: "caller")
        ]
        let model = CallStackAndCoresPanelModel.make(threads: [], frames: frames, selectedFrameLevel: 1)
        XCTAssertEqual(model.frames.map(\.isSelected), [false, true])
        XCTAssertEqual(model.frames[0].locationText, "idle.c:262")
        XCTAssertNil(model.frames[1].locationText)
        XCTAssertEqual(model.frames[0].levelLabel, "#0")
        XCTAssertEqual(model.frames[0].addressText, Address(0x4000).shortHex)
    }

    func testCoreCountLabel() {
        XCTAssertNil(CallStackAndCoresPanelModel.empty.coreCountLabel)
        let model = CallStackAndCoresPanelModel.make(
            threads: [
                ThreadInfo(id: "1", name: "a", targetID: "t1", state: "s"),
                ThreadInfo(id: "2", name: "b", targetID: "t2", state: "s")
            ],
            frames: [],
            selectedFrameLevel: 0
        )
        XCTAssertEqual(model.coreCountLabel, "2 core(s)")
    }
}
