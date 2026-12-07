import XCTest
import DebuggerCore
@testable import DebuggerUI

final class HexSearchTests: XCTestCase {
    private func chunk(_ text: String, unreadable: Set<Int> = []) -> MemoryChunk {
        MemoryChunk(address: Address(0x1000), bytes: Data(text.utf8), unreadableOffsets: unreadable)
    }

    func testQueryPattern() {
        XCTAssertNil(HexSearchQuery().pattern)
        XCTAssertEqual(HexSearchQuery(text: "ELF").pattern, [0x45, 0x4c, 0x46])
        XCTAssertEqual(HexSearchQuery(text: "7f 45 4c 46", mode: .hex).pattern, [0x7f, 0x45, 0x4c, 0x46])
        XCTAssertEqual(HexSearchQuery(text: "0x7f,0x45", mode: .hex).pattern, [0x7f, 0x45])
        XCTAssertNil(HexSearchQuery(text: "7f4", mode: .hex).pattern, "odd digit count")
        XCTAssertNil(HexSearchQuery(text: "zz", mode: .hex).pattern)
        XCTAssertTrue(HexSearchQuery(text: "a").ignoresCase)
        XCTAssertFalse(HexSearchQuery(text: "a", caseSensitive: true).ignoresCase)
        XCTAssertFalse(HexSearchQuery(text: "61", mode: .hex).ignoresCase, "hex bytes are exact")
    }

    func testMatchesIncludeOverlapsAndHonourCase() {
        let data = chunk("abcABCaaa")
        XCTAssertEqual(HexSearch.matches(of: Array("abc".utf8), in: data, ignoringCase: false), [0])
        XCTAssertEqual(HexSearch.matches(of: Array("abc".utf8), in: data, ignoringCase: true), [0, 3])
        XCTAssertEqual(HexSearch.matches(of: Array("aa".utf8), in: data, ignoringCase: false), [6, 7])
        XCTAssertEqual(HexSearch.matches(of: Array("aaaa".utf8), in: data, ignoringCase: false), [])
        XCTAssertEqual(HexSearch.matches(of: [], in: data, ignoringCase: false), [])
        XCTAssertEqual(HexSearch.matches(of: Array("abcABCaaaX".utf8), in: data, ignoringCase: false), [], "longer than the chunk")
    }

    func testMatchesSkipUnreadableBytes() {
        XCTAssertEqual(HexSearch.matches(of: [0x61], in: chunk("aaa", unreadable: [1]), ignoringCase: false), [0, 2])
    }

    func testMatchesAreCapped() {
        let zeros = MemoryChunk(address: Address(0), bytes: Data(count: HexSearch.maxMatches + 50))
        XCTAssertEqual(HexSearch.matches(of: [0], in: zeros, ignoringCase: false).count, HexSearch.maxMatches)
    }

    func testMatchIndexCovering() {
        let matches = [2, 3, 10]
        XCTAssertNil(HexSearch.matchIndex(covering: 1, matches: matches, length: 2))
        XCTAssertEqual(HexSearch.matchIndex(covering: 2, matches: matches, length: 2), 0)
        XCTAssertEqual(HexSearch.matchIndex(covering: 4, matches: matches, length: 2), 1, "overlapping matches")
        XCTAssertNil(HexSearch.matchIndex(covering: 5, matches: matches, length: 2))
        XCTAssertEqual(HexSearch.matchIndex(covering: 11, matches: matches, length: 2), 2)
        XCTAssertNil(HexSearch.matchIndex(covering: 12, matches: matches, length: 2))
        XCTAssertNil(HexSearch.matchIndex(covering: 2, matches: [], length: 2))
        XCTAssertNil(HexSearch.matchIndex(covering: 2, matches: matches, length: 0))
    }

    func testStatusText() {
        func status(_ q: HexSearchQuery, _ count: Int, _ index: Int?, memory: Bool = true) -> String? {
            HexSearch.statusText(query: q, matchCount: count, currentIndex: index, hasMemory: memory)
        }
        XCTAssertNil(status(HexSearchQuery(), 0, nil))
        XCTAssertEqual(status(HexSearchQuery(text: "z", mode: .hex), 0, nil), "Invalid hex bytes")
        XCTAssertEqual(status(HexSearchQuery(text: "a"), 0, nil, memory: false), "No memory loaded")
        XCTAssertEqual(status(HexSearchQuery(text: "a"), 0, nil), "No matches")
        XCTAssertEqual(status(HexSearchQuery(text: "a"), 12, 2), "3 of 12")
        XCTAssertEqual(status(HexSearchQuery(text: "a"), HexSearch.maxMatches, 0), "1 of \(HexSearch.maxMatches)+")
    }

    func testGridHighlight() {
        let model = HexGridViewModel(chunk: chunk("xxabxxab"), searchMatches: [2, 6], searchLength: 2, currentMatchOffset: 6)
        XCTAssertEqual(model.row(at: 0).bytes.map(\.search), [.none, .none, .match, .match, .none, .none, .current, .current])
        XCTAssertEqual(model.revealTarget, HexRevealTarget(matchOffset: 6, firstRow: 0, lastRow: 0))
        XCTAssertEqual(HexGridViewModel(chunk: nil, searchMatches: [30], searchLength: 4, currentMatchOffset: 30).revealTarget,
                       HexRevealTarget(matchOffset: 30, firstRow: 1, lastRow: 2))
        XCTAssertNil(HexGridViewModel(chunk: nil).revealTarget)
    }

    func testPaneModelSearchState() {
        func make(_ q: HexSearchQuery, _ count: Int, _ index: Int?) -> HexPaneModel {
            HexPaneModel.make(baseAddress: Address(0x1000), memorySpace: .virtual, capabilities: [], isPaused: false,
                              inspectorLabel: "", searchQuery: q, searchMatches: Array(0..<count), searchIndex: index,
                              chunk: chunk("xx"))
        }
        let none = make(HexSearchQuery(), 0, nil)
        XCTAssertNil(none.searchStatusText)
        XCTAssertFalse(none.searchFailed)
        XCTAssertFalse(none.canStepMatches)

        XCTAssertTrue(make(HexSearchQuery(text: "a"), 0, nil).searchFailed)
        XCTAssertFalse(make(HexSearchQuery(text: "a"), 1, 0).canStepMatches)
        let many = make(HexSearchQuery(text: "a"), 3, 1)
        XCTAssertEqual(many.searchStatusText, "2 of 3")
        XCTAssertTrue(many.canStepMatches)
        XCTAssertFalse(many.searchFailed)
    }

    @MainActor
    func testStoreSearchSteppingAndRefresh() {
        let memory = MemoryStore()
        memory.hexChunk = chunk("ab-ab-ab")
        memory.setHexSearch(HexSearchQuery(text: "ab"))
        XCTAssertEqual(memory.hexSearchMatches, [0, 3, 6])
        XCTAssertEqual(memory.hexSearchIndex, 0)
        XCTAssertEqual(memory.hexSearchLength, 2)

        memory.nextHexMatch()
        XCTAssertEqual(memory.currentHexMatchOffset, 3)
        memory.nextHexMatch()
        memory.nextHexMatch()
        XCTAssertEqual(memory.currentHexMatchOffset, 0, "wraps to the first")
        memory.previousHexMatch()
        XCTAssertEqual(memory.currentHexMatchOffset, 6, "wraps to the last")

        memory.hexChunk = chunk("xx-ab-ab")                  // refresh: match at 6 still exists
        XCTAssertEqual(memory.hexSearchMatches, [3, 6])
        XCTAssertEqual(memory.currentHexMatchOffset, 6)
        memory.hexChunk = chunk("ab-xx-xx")                  // gone: back to the first
        XCTAssertEqual(memory.currentHexMatchOffset, 0)

        memory.setHexSearch(HexSearchQuery(text: "zz"))
        XCTAssertTrue(memory.hexSearchMatches.isEmpty)
        XCTAssertNil(memory.hexSearchIndex)
        memory.nextHexMatch()                                // no-op without matches
        XCTAssertNil(memory.hexSearchIndex)

        memory.setHexSearch(HexSearchQuery(text: "ab"))
        memory.reset()
        XCTAssertEqual(memory.hexSearch, HexSearchQuery())
        XCTAssertTrue(memory.hexSearchMatches.isEmpty)
    }
}
