import XCTest
import DebuggerCore
@testable import DebuggerUI

final class SourcePanePresentationTests: XCTestCase {
    private let tabs = [
        OpenSourceTab(path: "/src/main.c", lines: []),
        OpenSourceTab(path: "/src/mmu.c", lines: []),
        OpenSourceTab(path: "/src/util.c", lines: []),
    ]

    func testTabMarkersPCWinsOverBreakpoint() {
        let bps = [
            Breakpoint(id: "1", kind: .software, location: SourceLocation(file: "main.c", fullPath: "/src/main.c", line: 3), originalLocation: "main.c:3"),
            Breakpoint(id: "2", kind: .software, location: SourceLocation(file: "mmu.c", fullPath: "/src/mmu.c", line: 9), originalLocation: "mmu.c:9"),
        ]
        let models = SourceTabModel.make(tabs: tabs, activeFile: "/src/mmu.c", pcFile: "/src/main.c", breakpoints: bps)
        XCTAssertEqual(models.map(\.marker), [.pc, .breakpoint, .none])
        XCTAssertEqual(models.map(\.isActive), [false, true, false])
        XCTAssertEqual(models[1].displayName, "mmu.c")
    }

    func testHeaderLineOnlyInPCFile() {
        let inPC = SourcePaneHeaderModel.make(activeFile: "/src/main.c", pcFile: "/src/main.c", activeLine: 42)
        XCTAssertEqual(inPC.title, "/src/main.c")
        XCTAssertEqual(inPC.pcLineText, "Line 42")

        XCTAssertNil(SourcePaneHeaderModel.make(activeFile: "/src/mmu.c", pcFile: "/src/main.c", activeLine: 42).pcLineText)
        XCTAssertEqual(SourcePaneHeaderModel.make(activeFile: nil, pcFile: nil, activeLine: nil).title, "No Source Loaded")
    }

    func testContentState() {
        XCTAssertEqual(SourcePaneContent.make(hasLines: true, missingPath: "/x.c"), .canvas)
        XCTAssertEqual(SourcePaneContent.make(hasLines: false, missingPath: "/x.c"), .missing(path: "/x.c"))
        XCTAssertEqual(SourcePaneContent.make(hasLines: false, missingPath: nil), .noFile)
    }

    func testBrowserFilter() {
        let files = ["/src/Main.c", "/src/mmu.c", "/lib/util.h"]
        let all = SourceFileBrowserRow.filter(files: files, query: "  ", openPaths: ["/src/mmu.c"])
        XCTAssertEqual(all.map(\.path), files)
        XCTAssertEqual(all.map(\.isOpen), [false, true, false])
        XCTAssertEqual(all[0].fileName, "Main.c")

        XCTAssertEqual(SourceFileBrowserRow.filter(files: files, query: " main ", openPaths: []).map(\.path), ["/src/Main.c"])
        XCTAssertEqual(SourceFileBrowserRow.filter(files: files, query: "SRC", openPaths: []).count, 2)
        XCTAssertTrue(SourceFileBrowserRow.filter(files: files, query: "nope", openPaths: []).isEmpty)
    }

    func testMakeCollectsOpenPaths() {
        let model = SourcePaneModel.make(activeFile: nil, activeLine: nil, pcFile: nil, activeLines: ["x"], missingPath: nil,
                                         openTabs: tabs, breakpoints: [], availableFiles: [])
        XCTAssertEqual(model.openPaths, Set(tabs.map(\.path)))
        XCTAssertEqual(model.content, .canvas)
    }
}
