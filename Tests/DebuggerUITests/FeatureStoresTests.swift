import XCTest
import DebuggerCore
@testable import DebuggerUI

/// Session stand-in: no backend, records what features ask of the core.
@MainActor
private final class FakeSession: DebugSession {
    var backend: (any DebuggerBackend)? = nil
    var status: SessionStatus = .disconnected
    var architecture: TargetArchitecture = .x86_64
    var capabilities: BackendCapabilities = []
    var activePC: Address?
    var selectedFrameIndex = 0
    var currentThreadID: String?
    var registerValues: [RegisterValue] = []
    var topFrameLocation: SourceLocation?
    var referencedSourcePaths: [String] = []

    var backendActions = 0
    var logged: [String] = []

    func beginLoading(_ label: String) -> UUID { UUID() }
    func endLoading(_ token: UUID) {}
    func report(_ message: String) { logged.append(message) }
    func runBackendAction(_ operation: @escaping @MainActor (any DebuggerBackend) async throws -> Void) { backendActions += 1 }
    func refreshAll(forceFull: Bool) async {}
    func syncWorkspaceToSourceFile(path: String, line: Int?) async {}
}

/// Feature stores and their pure helpers, driven without a backend.
final class FeatureStoresTests: XCTestCase {
    private func freshDefaults() -> UserDefaults {
        let name = "archer-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    // MARK: - DebugStore wiring

    @MainActor
    func testDebugStoreAttachesEveryFeature() {
        let store = DebugStore(registry: BackendRegistry(), defaults: freshDefaults())
        XCTAssertTrue(store.console.session === store)
        XCTAssertTrue(store.breakpoints.session === store)
        XCTAssertTrue(store.registers.session === store)
        XCTAssertTrue(store.variables.session === store)
        XCTAssertTrue(store.disassembly.session === store)
        XCTAssertTrue(store.memory.session === store)
        XCTAssertTrue(store.source.session === store)
    }

    @MainActor
    func testSessionReferencedSourcePaths() {
        let store = DebugStore(registry: BackendRegistry(), defaults: freshDefaults())
        store.breakpoints.items = [
            Breakpoint(id: "1", kind: .software, location: SourceLocation(file: "a.c", fullPath: "/src/a.c", line: 3), originalLocation: "a.c:3"),
            Breakpoint(id: "2", kind: .hardware, address: Address(0x10), originalLocation: "*0x10"),
        ]
        XCTAssertEqual(store.referencedSourcePaths, ["/src/a.c"])
        XCTAssertNil(store.topFrameLocation)
    }

    // MARK: - Console

    @MainActor
    func testConsoleKeepsNewestLines() {
        XCTAssertEqual(ConsoleStore.appending([4, 5], to: [1, 2, 3], limit: 4), [2, 3, 4, 5])
        XCTAssertEqual(ConsoleStore.appending([4], to: [1], limit: 4), [1, 4])
    }

    @MainActor
    func testConsoleIgnoresBlankCommands() {
        let session = FakeSession()
        let console = ConsoleStore()
        console.session = session
        console.execute("   ")
        console.executeMonitor("")
        XCTAssertEqual(session.backendActions, 0)
        console.execute("info registers")
        console.executeMonitor("info mem")
        XCTAssertEqual(session.backendActions, 2)
    }

    // MARK: - Breakpoints

    @MainActor
    func testBreakpointLookupsAndKind() {
        let items = [
            Breakpoint(id: "1", kind: .software, location: SourceLocation(file: "a.c", fullPath: "/src/a.c", line: 3), originalLocation: "a.c:3"),
            Breakpoint(id: "2", kind: .hardware, address: Address(0x10), originalLocation: "*0x10"),
        ]
        XCTAssertEqual(BreakpointsStore.breakpoint(in: items, file: "/src/a.c", line: 3)?.id, "1")
        XCTAssertNil(BreakpointsStore.breakpoint(in: items, file: "/src/a.c", line: 4))
        XCTAssertEqual(BreakpointsStore.breakpoint(in: items, address: Address(0x10))?.id, "2")
        XCTAssertEqual(BreakpointsStore.preferredKind(for: [.hardwareBreakpoints]), .hardware)
        XCTAssertEqual(BreakpointsStore.preferredKind(for: []), .software)
        XCTAssertNil(BreakpointsStore.normalizedCondition("  \n"))
        XCTAssertEqual(BreakpointsStore.normalizedCondition(" x > 1 "), "x > 1")
        XCTAssertNil(BreakpointsStore.normalizedCondition(nil))
    }

    @MainActor
    func testBreakpointEditsGoThroughSession() {
        let session = FakeSession()
        let store = BreakpointsStore()
        store.session = session
        store.toggle(address: Address(0x10))
        store.setCondition(id: "1", condition: "")
        XCTAssertEqual(session.backendActions, 2)
    }

    // MARK: - Registers

    @MainActor
    func testRegisterHelpers() {
        let values = [RegisterValue(number: 0, name: "RIP", rawHex: "0x1000"), RegisterValue(number: 1, name: "flags", rawHex: "zz")]
        XCTAssertEqual(RegistersStore.register(named: "rip", in: values)?.numericValue, 0x1000)
        XCTAssertNil(RegistersStore.register(named: "rsp", in: values))

        let bit = FlagBit(name: "ZF", bitIndex: 6, isSet: false, description: "Zero")
        XCTAssertEqual(RegistersStore.togglingBit(bit, in: 0x2), 0x42)
        XCTAssertEqual(RegistersStore.togglingBit(bit, in: 0x42), 0x2)

        XCTAssertEqual(RegistersStore.inspectorBytes(for: values[0]), Data([0x00, 0x10, 0, 0, 0, 0, 0, 0]))
        XCTAssertNil(RegistersStore.inspectorBytes(for: values[1]))
    }

    @MainActor
    func testRegisterValueLookupIsCaseInsensitive() {
        let store = RegistersStore()
        store.values = [RegisterValue(number: 0, name: "PC", rawHex: "0x40")]
        XCTAssertEqual(store.value(named: "pc"), 0x40)
    }

    // MARK: - Variables

    @MainActor
    func testRemoveWatchAndReset() {
        let store = VariablesStore()
        store.watches = [VariableNode(id: "w1", name: "a", typeName: "int", value: "1"),
                         VariableNode(id: "w2", name: "b", typeName: "int", value: "2")]
        store.removeWatch(id: "w1")
        XCTAssertEqual(store.watches.map(\.id), ["w2"])
        store.changedNames = ["b"]
        store.reset()
        XCTAssertTrue(store.watches.isEmpty)
        XCTAssertTrue(store.changedNames.isEmpty)
    }

    @MainActor
    func testAddWatchSkipsBlankExpressions() {
        let session = FakeSession()
        let store = VariablesStore()
        store.session = session
        store.addWatch(expression: "  ")
        XCTAssertEqual(session.backendActions, 0)
        store.addWatch(expression: "count")
        XCTAssertEqual(session.backendActions, 1)
    }

    // MARK: - Disassembly

    @MainActor
    func testDisassemblyColumnsPersistAndKeepOneVisible() {
        let defaults = freshDefaults()
        let store = DisassemblyStore(defaults: defaults)
        XCTAssertEqual(store.visibleColumns, DisassemblyColumn.defaultVisible)

        store.showAllColumns()
        store.setColumn(.opcodes, visible: false)
        XCTAssertFalse(store.isColumnVisible(.opcodes))
        XCTAssertEqual(DisassemblyStore(defaults: defaults).visibleColumns, store.visibleColumns)

        let only: Set<DisassemblyColumn> = [.mnemonic]
        XCTAssertEqual(DisassemblyStore.settingColumn(.mnemonic, visible: false, in: only), only)
        XCTAssertEqual(DisassemblyStore.settingColumn(.opcodes, visible: false, in: only), only)
        XCTAssertEqual(DisassemblyStore.settingColumn(.opcodes, visible: true, in: only), [.mnemonic, .opcodes])

        store.resetColumns()
        XCTAssertEqual(store.visibleColumns, DisassemblyColumn.defaultVisible)
    }

    @MainActor
    func testDisassemblyRestoredColumnsFallback() {
        XCTAssertEqual(DisassemblyStore.restoredColumns(from: nil), DisassemblyColumn.defaultVisible)
        XCTAssertEqual(DisassemblyStore.restoredColumns(from: try! JSONEncoder().encode([DisassemblyColumn]())), DisassemblyColumn.defaultVisible)
        XCTAssertEqual(DisassemblyStore.restoredColumns(from: try! JSONEncoder().encode([DisassemblyColumn.mnemonic])), [.mnemonic])
    }

    @MainActor
    func testDisassemblyFocusAndReset() {
        let session = FakeSession()
        session.activePC = Address(0x400)
        let store = DisassemblyStore(defaults: freshDefaults())
        store.session = session
        XCTAssertEqual(store.focusAddress, Address(0x400))
        store.selectedAddress = Address(0x500)
        XCTAssertEqual(store.focusAddress, Address(0x500))

        store.highlight(token: "rax")
        XCTAssertEqual(store.syntax, .intel)
        store.reset(syntax: .att)
        XCTAssertNil(store.selectedAddress)
        XCTAssertNil(store.highlightedToken)
        XCTAssertEqual(store.syntax, .att, "the header shows the syntax the backend was told")
    }

    // MARK: - Memory

    @MainActor
    func testHexAnchorPriorityAndLock() {
        let region = MemoryRegion(start: Address(0x9000), end: Address(0xa000), permissions: [.read], name: "heap")
        XCTAssertEqual(MemoryStore.anchorAddress(stackPointer: Address(1), pc: Address(2), firstRegion: region), Address(1))
        XCTAssertEqual(MemoryStore.anchorAddress(stackPointer: nil, pc: Address(2), firstRegion: region), Address(2))
        XCTAssertEqual(MemoryStore.anchorAddress(stackPointer: nil, pc: nil, firstRegion: region), Address(0x9000))
        XCTAssertNil(MemoryStore.anchorAddress(stackPointer: nil, pc: nil, firstRegion: nil))

        let session = FakeSession()
        session.activePC = Address(0x4000)
        let memory = MemoryStore()
        memory.session = session
        memory.anchorHexIfNeeded()
        XCTAssertEqual(memory.hexBaseAddress, Address(0x4000))

        session.activePC = Address(0x8000)
        memory.anchorHexIfNeeded()                        // anchors only once
        XCTAssertEqual(memory.hexBaseAddress, Address(0x4000))

        memory.reset()
        memory.hexLockExpression = "$sp"
        memory.anchorHexIfNeeded()                        // a locked expression wins
        XCTAssertEqual(memory.hexBaseAddress, Address(0x4000))
    }

    @MainActor
    func testShowHexByteCount() {
        let memory = MemoryStore()
        XCTAssertEqual(memory.hexByteCount, MemoryStore.defaultHexByteCount)
        memory.showHex(at: Address(0x1000), space: .virtual, count: 4096)
        XCTAssertEqual(memory.hexByteCount, 4096)
        memory.showHex(at: Address(0x2000), space: nil)      // plain navigation goes back to the default
        XCTAssertEqual(memory.hexByteCount, MemoryStore.defaultHexByteCount)
        memory.showHex(at: Address(0x2000), space: nil, count: 0)
        XCTAssertEqual(memory.hexByteCount, 1)
        memory.showHex(at: Address(0x2000), space: nil, count: 512)
        memory.reset()
        XCTAssertEqual(memory.hexByteCount, MemoryStore.defaultHexByteCount)
    }

    @MainActor
    func testShowHexClearsLockAndInspect() {
        let memory = MemoryStore()
        memory.hexLockExpression = "$sp"
        memory.showHex(at: Address(0x1234), space: .physical)
        XCTAssertEqual(memory.hexBaseAddress, Address(0x1234))
        XCTAssertEqual(memory.hexLockExpression, "")
        XCTAssertEqual(memory.hexMemorySpace, .physical)

        memory.inspect(.memory(Address(0x10), .virtual), bytes: Data([1, 2]))
        XCTAssertEqual(memory.inspectorBytes, Data([1, 2]))
        XCTAssertEqual(memory.inspectorLabel, Address(0x10).shortHex)
        memory.reset()
        XCTAssertNil(memory.inspected)
        XCTAssertTrue(memory.inspectorBytes.isEmpty)

        memory.inspect(.register("rax"), bytes: Data([1]))
        memory.clearInspection()
        XCTAssertNil(memory.inspected)
        XCTAssertEqual(memory.inspectorLabel, "")
    }

    // MARK: - Source

    @MainActor
    func testSourceHelpers() {
        XCTAssertEqual(SourceStore.seededRoots(workingDirectory: "/w", existing: ["/a", "/w"]), ["/w", "/a"])
        XCTAssertEqual(SourceStore.seededRoots(workingDirectory: "", existing: ["/a"]), ["/a"])

        XCTAssertEqual(SourceStore.mergedFileList([["/x/b.c", " /y/A.c "], ["/x/b.c", ""], ["/z/c.h"]]),
                       ["/y/A.c", "/x/b.c", "/z/c.h"])

        XCTAssertEqual(SourceStore.nextTabIndex(afterClosing: 2, remaining: 2), 1)
        XCTAssertEqual(SourceStore.nextTabIndex(afterClosing: 0, remaining: 2), 0)
        XCTAssertNil(SourceStore.nextTabIndex(afterClosing: 0, remaining: 0))

        let paths = ["/a.c", "/b.c", "/c.c"]
        XCTAssertEqual(SourceStore.adjacentTabPath(paths, active: "/b.c", offset: 1), "/c.c")
        XCTAssertEqual(SourceStore.adjacentTabPath(paths, active: "/c.c", offset: 1), "/a.c")
        XCTAssertEqual(SourceStore.adjacentTabPath(paths, active: "/a.c", offset: -1), "/c.c")
        XCTAssertEqual(SourceStore.adjacentTabPath(paths, active: "/missing.c", offset: 1), "/a.c")
        XCTAssertEqual(SourceStore.adjacentTabPath(paths, active: nil, offset: -1), "/c.c")
        XCTAssertNil(SourceStore.adjacentTabPath(["/a.c"], active: "/a.c", offset: 1))
        XCTAssertNil(SourceStore.adjacentTabPath([], active: nil, offset: 1))
    }

    @MainActor
    func testSourceTabKeyboardCommands() {
        let source = SourceStore()
        source.session = FakeSession()
        source.tabs = [OpenSourceTab(path: "/a.c", lines: ["a"]), OpenSourceTab(path: "/b.c", lines: ["b"])]
        source.selectTab(path: "/a.c")

        source.selectAdjacentTab(offset: 1)
        XCTAssertEqual(source.activeFile, "/b.c")
        source.selectAdjacentTab(offset: 1)
        XCTAssertEqual(source.activeFile, "/a.c")

        source.closeActiveTab()
        XCTAssertEqual(source.tabs.map(\.path), ["/b.c"])
        XCTAssertEqual(source.activeFile, "/b.c")
        source.closeActiveTab()
        XCTAssertTrue(source.tabs.isEmpty)
        XCTAssertNil(source.activeFile)
        source.closeActiveTab()   // nothing open: no-op
    }

    @MainActor
    func testSourceTabsSelectAndClose() {
        let source = SourceStore()
        source.session = FakeSession()
        source.tabs = [OpenSourceTab(path: "/a.c", lines: ["a"]), OpenSourceTab(path: "/b.c", lines: ["b"])]
        source.pcFile = "/b.c"
        source.activeLine = 7

        source.selectTab(path: "/b.c")
        XCTAssertEqual(source.activeFile, "/b.c")
        XCTAssertEqual(source.activeLines, ["b"])
        XCTAssertEqual(source.highlightedLine, 7)             // PC file restores the PC line

        source.selectTab(path: "/a.c")
        XCTAssertNil(source.highlightedLine)

        source.closeTab(path: "/a.c")                          // closing the active tab activates its neighbour
        XCTAssertEqual(source.activeFile, "/b.c")
        source.closeTab(path: "/b.c")
        XCTAssertNil(source.activeFile)
        XCTAssertTrue(source.activeLines.isEmpty)
    }

    /// Runs `body` on the main actor and spins the run loop until it finishes.
    @MainActor
    private func runToCompletion(_ body: @escaping @MainActor () async -> Void) {
        var done = false
        Task { @MainActor in await body(); done = true }
        let deadline = Date().addingTimeInterval(2)
        while !done && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.005)) }
        XCTAssertTrue(done)
    }

    @MainActor
    func testStopWithoutSourceForgetsThePCLineAndShowsTheNearestCaller() {
        let source = SourceStore()
        source.tabs = [OpenSourceTab(path: "/src/words.c", lines: (1...30).map { "line \($0)" })]
        source.setPCLine(22)
        runToCompletion {
            await source.load(location: SourceLocation(file: "words.c", fullPath: "/src/words.c", line: 22), isActivePC: true)
        }
        XCTAssertEqual(source.pcFile, "/src/words.c")

        // Stopped inside a library function called from line 9.
        runToCompletion {
            await source.showStopWithoutSource(nearest: SourceLocation(file: "words.c", fullPath: "/src/words.c", line: 9))
        }
        XCTAssertNil(source.activeLine)
        XCTAssertNil(source.pcFile)
        XCTAssertEqual(source.activeFile, "/src/words.c")
        XCTAssertEqual(source.highlightedLine, 9)

        // No frame with source at all: nothing is marked.
        runToCompletion { await source.showStopWithoutSource(nearest: nil) }
        XCTAssertNil(source.activeLine)
        XCTAssertNil(source.highlightedLine)
    }
}
