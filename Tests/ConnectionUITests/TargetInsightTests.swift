import XCTest
import SwiftUI
import DebuggerCore
@testable import ConnectionUI

/// Backends shaped like LLDB (Mach-O executable + dSYM + slice), GDB (ELF symbol file) and Mock (no file).
private enum Fixtures {
    static let exe = ConnectionField(key: "exe", label: "Exe", kind: .path(ConnectionPathSpec(browseTitle: "")),
                                     defaultValue: .string(""),
                                     derives: [.parentDirectory(into: TargetConnectionConfig.CommonKey.workingDirectory),
                                               .adjacentDSYM(into: "dsym")])
    static let dsym = ConnectionField(key: "dsym", label: "dSYM", kind: .path(ConnectionPathSpec(browseTitle: "")),
                                      defaultValue: .string(""))
    static let symbolFile = ConnectionField(key: "symbolFile", label: "ELF", kind: .path(ConnectionPathSpec(browseTitle: "")),
                                            defaultValue: .string(""),
                                            derives: [.parentDirectory(into: TargetConnectionConfig.CommonKey.workingDirectory)])

    static let lldb = BackendDescriptor(
        id: "lldb", displayName: "LLDB", subtitle: "", capabilities: [.debugSymbolLoading, .symbolTable],
        connectionFields: [exe, dsym],
        targetFiles: TargetFileSupport(formats: [.machO], programFieldKey: "exe", debugSymbolsFieldKey: "dsym",
                                       architectureSliceKey: "slice",
                                       firstStop: { config, language in
                                           config["runTo"]?.string.map { .functions([$0], fromSetting: true) }
                                               ?? .functions(language?.entryFunctions ?? ["main"], fromSetting: false)
                                       }),
        factory: { fatalError("unused") })
    static let gdb = BackendDescriptor(
        id: "gdb", displayName: "GDB", subtitle: "", capabilities: [.monitorCommands, .physicalMemoryRead],
        connectionFields: [symbolFile],
        targetFiles: TargetFileSupport(formats: [.elf], programFieldKey: "symbolFile",
                                       emptyProgramNote: TargetNote(.info, "No symbol file.")),
        factory: { fatalError("unused") })
    static let mock = BackendDescriptor(id: "mock", displayName: "Mock", subtitle: "", capabilities: [],
                                        factory: { fatalError("unused") })
    static let all = [mock, lldb, gdb]

    static let perspectives = StartPerspectiveOptions(
        options: [.init(id: "source", title: "Source"), .init(id: "hybrid", title: "Hybrid"), .init(id: "low-level", title: "Low-Level")],
        withSourceID: "hybrid", withoutSourceID: "low-level")
}

final class TargetInsightTests: XCTestCase {
    /// Runs the main run loop (and so main-actor tasks) until `condition` holds or 2 s pass.
    @MainActor
    private func spin(until condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(2)
        while !condition() && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.005))
        }
    }

    private func lldbConfig(_ path: String = "/bin/app", _ extra: [String: ConnectionValue] = [:]) -> TargetConnectionConfig {
        TargetConnectionConfig(backendID: "lldb", settings: ["exe": .string(path)].merging(extra) { $1 })
    }

    private func inspection(for config: TargetConnectionConfig, _ info: BinaryInfo?) -> TargetInspection {
        TargetInspection(request: Fixtures.lldb.targetFiles!.request(for: config), info: info)
    }

    private func make(_ config: TargetConnectionConfig, _ inspection: TargetInspection?) -> TargetInsightModel? {
        TargetInsightModel.make(descriptors: Fixtures.all, config: config, inspection: inspection,
                                perspectives: Fixtures.perspectives)
    }

    func testShownOnlyForTheInspectedFile() throws {
        let config = lldbConfig()
        let info = BinaryInfo(path: "/bin/app", format: .machO, kind: .executable, architecture: .aarch64, hasSymbolTable: true)
        XCTAssertNil(make(config, nil), "not read yet")
        XCTAssertNil(make(lldbConfig("/bin/other"), inspection(for: config, info)), "stale result is hidden")

        let insight = try XCTUnwrap(make(config, inspection(for: config, info)))
        XCTAssertEqual(insight.summary, "Mach-O arm64 executable · no debug info")
        XCTAssertNil(insight.suggestion)
        XCTAssertEqual(insight.perspective?.resolvedTitle, "Low-Level")
        XCTAssertEqual(insight.perspective?.reason, "no source info")
        XCTAssertEqual(insight.perspective?.selectedID, "")
    }

    func testSaysTheLanguageAndWhereItFirstStops() throws {
        let rust = BinaryInfo(path: "/bin/app", format: .machO, kind: .executable, hasSymbolTable: true,
                              hasEmbeddedDWARF: true, language: .rust)
        let config = lldbConfig()
        let insight = try XCTUnwrap(make(config, inspection(for: config, rust)))
        XCTAssertEqual(insight.language, .rust)
        XCTAssertEqual(insight.firstStop,
                       "Stops first at `/^[A-Za-z_][A-Za-z0-9_]*::main$/`, else `main` (the defaults for Rust)")

        let custom = lldbConfig("/bin/app", ["runTo": .string("app::start")])
        XCTAssertEqual(try XCTUnwrap(make(custom, inspection(for: custom, rust))).firstStop,
                       "Stops first at `app::start` (from Run to)")

        let unknown = BinaryInfo(path: "/bin/app", format: .machO, kind: .executable)
        let plain = try XCTUnwrap(make(config, inspection(for: config, unknown)))
        XCTAssertNil(plain.language)
        XCTAssertEqual(plain.firstStop, "Stops first at `main` (the defaults)")

        let gdb = TargetConnectionConfig(backendID: "gdb", settings: ["symbolFile": .string("/k.elf")])
        let elf = BinaryInfo(path: "/k.elf", format: .elf, kind: .executable, language: .rust)
        let gdbInsight = try XCTUnwrap(make(gdb, TargetInspection(request: Fixtures.gdb.targetFiles!.request(for: gdb), info: elf)))
        XCTAssertEqual(gdbInsight.language, .rust)
        XCTAssertNil(gdbInsight.firstStop, "the backend doesn't say")
    }

    func testFirstStopLines() {
        XCTAssertEqual(TargetInsightModel.firstStopLine(.none, language: .c), "Runs without stopping, until a breakpoint")
        XCTAssertEqual(TargetInsightModel.firstStopLine(.entryPoint, language: .c), "Stops first at the entry point, in the loader")
        XCTAssertEqual(TargetInsightModel.firstStopLine(.functions(["main.main", "main"], fromSetting: false), language: .go),
                       "Stops first at `main.main`, else `main` (the defaults for Go)")
    }

    func testPerspectiveFollowsSourceAndTheChoice() throws {
        let info = BinaryInfo(path: "/bin/app", format: .machO, kind: .executable, hasSymbolTable: true, hasEmbeddedDWARF: true)
        let auto = lldbConfig()
        XCTAssertEqual(try XCTUnwrap(make(auto, inspection(for: auto, info))).perspective?.resolvedTitle, "Hybrid")

        let chosen = lldbConfig("/bin/app", [TargetConnectionConfig.startPerspectiveKey: .string("source")])
        let perspective = try XCTUnwrap(make(chosen, inspection(for: chosen, info))?.perspective)
        XCTAssertEqual(perspective.resolvedTitle, "Source")
        XCTAssertEqual(perspective.reason, "chosen")
        XCTAssertEqual(perspective.selectedID, "source")

        XCTAssertNil(TargetInsightModel.make(descriptors: Fixtures.all, config: auto, inspection: inspection(for: auto, info),
                                             perspectives: .none)?.perspective)
    }

    func testResolve() {
        let p = Fixtures.perspectives
        XCTAssertEqual(p.resolve(setting: nil, hasSource: false), "low-level")
        XCTAssertEqual(p.resolve(setting: "", hasSource: true), "hybrid")
        XCTAssertEqual(p.resolve(setting: nil, hasSource: nil), "hybrid", "unknown keeps the usual one")
        XCTAssertEqual(p.resolve(setting: "source", hasSource: false), "source")
        XCTAssertEqual(p.resolve(setting: "removed", hasSource: false), "low-level", "an unregistered id is Auto")
    }

    func testWrongFormatOffersTheSwitchInsteadOfThePerspective() throws {
        let config = lldbConfig("/bin/kernel.elf")
        let elf = BinaryInfo(path: "/bin/kernel.elf", format: .elf, kind: .executable, architecture: .aarch64, hasSymbolTable: true)
        let insight = try XCTUnwrap(make(config, inspection(for: config, elf)))
        XCTAssertEqual(insight.suggestion, .init(backendID: "gdb", displayName: "GDB"))
        XCTAssertNil(insight.perspective)
    }

    func testSlicePickerForUniversalBinaries() throws {
        let config = lldbConfig()
        let fat = BinaryInfo(path: "/bin/app", format: .machOUniversal, kind: .executable, architecture: .aarch64,
                             slices: [.x86_64, .aarch64], hasSymbolTable: true)
        let picker = try XCTUnwrap(make(config, inspection(for: config, fat))?.slicePicker)
        XCTAssertEqual(picker, .init(key: "slice", slices: [.x86_64, .aarch64], selected: .aarch64))
    }

    func testEmptyProgramAndBackendsWithoutFiles() throws {
        let gdb = TargetConnectionConfig(backendID: "gdb")
        let insight = try XCTUnwrap(TargetInsightModel.make(descriptors: Fixtures.all, config: gdb, inspection: nil,
                                                            perspectives: Fixtures.perspectives))
        XCTAssertEqual(insight.notes.map(\.message), ["No symbol file."])
        XCTAssertEqual(insight.perspective?.resolvedTitle, "Low-Level")
        XCTAssertNil(make(TargetConnectionConfig(backendID: "lldb"), nil), "LLDB with no file says nothing")
        XCTAssertNil(make(TargetConnectionConfig(backendID: "mock"), nil))
    }

    // MARK: Edits

    func testSwitchingBackendCarriesTheFile() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("archer-switch-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let path = root.appendingPathComponent("app").path
        FileManager.default.createFile(atPath: path, contents: Data())
        FileManager.default.createFile(atPath: path + ".dSYM", contents: Data())

        let gdb = TargetConnectionConfig(backendID: "gdb", settings: ["symbolFile": .string(path),
                                                                      "dsym": .string("/old/other.dSYM"),
                                                                      "slice": .string("i386:x86-64")])
        let switched = ConnectionConfigEditor.switchingBackend(to: Fixtures.lldb, in: gdb, descriptors: Fixtures.all)
        XCTAssertEqual(switched.backendID, "lldb")
        XCTAssertEqual(switched["exe"], .string(path))
        XCTAssertEqual(switched["dsym"], .string(path + ".dSYM"), "the old file's dSYM is replaced")
        XCTAssertNil(switched["slice"], "a slice chosen for another file is dropped")
        XCTAssertEqual(switched.workingDirectory, root.standardizedFileURL.path)

        let empty = ConnectionConfigEditor.switchingBackend(to: Fixtures.lldb, in: TargetConnectionConfig(backendID: "gdb"),
                                                            descriptors: Fixtures.all)
        XCTAssertEqual(empty.backendID, "lldb")
        XCTAssertNil(empty["exe"])
    }

    func testOpeningAFilePicksABackendThatDebugsIt() {
        let fromMock = TargetConnectionConfig(backendID: "mock")
        let elf = ConnectionConfigEditor.openingFile("/k/kernel.elf", format: .elf, in: fromMock, descriptors: Fixtures.all)
        XCTAssertEqual(elf.backendID, "gdb")
        XCTAssertEqual(elf["symbolFile"], .string("/k/kernel.elf"))

        let macho = ConnectionConfigEditor.openingFile("/bin/app", format: .machOUniversal, in: elf, descriptors: Fixtures.all)
        XCTAssertEqual(macho.backendID, "lldb")
        XCTAssertEqual(macho["exe"], .string("/bin/app"))

        let unknown = ConnectionConfigEditor.openingFile("/notes.txt", format: .unknown, in: macho, descriptors: Fixtures.all)
        XCTAssertEqual(unknown.backendID, "lldb", "an unreadable file stays with the selected backend")
        XCTAssertEqual(unknown["exe"], .string("/notes.txt"))
    }

    func testCapabilityChips() {
        XCTAssertEqual(CapabilityChips.make(Fixtures.lldb), ["Mach-O", "dSYM loading"])
        XCTAssertEqual(CapabilityChips.make(Fixtures.gdb), ["ELF", "QEMU monitor", "Physical memory"])
        XCTAssertEqual(CapabilityChips.make(Fixtures.mock), [])
        XCTAssertEqual(BackendCardModel.make(descriptors: [Fixtures.gdb], selectedID: "gdb").first?.chips.first, "ELF")
    }

    // MARK: Recent targets

    private func entry(_ path: String, backend: String = "lldb", uuid: String? = nil) -> RecentTarget {
        RecentTarget(path: path, backendID: backend, uuid: uuid, lastUsed: Date(timeIntervalSince1970: 0),
                     config: TargetConnectionConfig(backendID: backend, settings: ["exe": .string(path)]))
    }

    func testRecentListMovesToFrontAndCaps() {
        var list: [RecentTarget] = []
        for i in 0..<10 { list = RecentTargets.recording(entry("/bin/\(i)"), in: list) }
        XCTAssertEqual(list.count, RecentTargets.limit)
        XCTAssertEqual(list.first?.path, "/bin/9")
        list = RecentTargets.recording(entry("/bin/5"), in: list)
        XCTAssertEqual(list.map(\.path).prefix(2), ["/bin/5", "/bin/9"])
        XCTAssertEqual(Set(list.map(\.id)).count, list.count, "no duplicates")
    }

    func testRecentEntryNeedsAFile() {
        XCTAssertNil(RecentTargets.entry(for: TargetConnectionConfig(backendID: "lldb"), descriptors: Fixtures.all, uuid: nil))
        XCTAssertNil(RecentTargets.entry(for: TargetConnectionConfig(backendID: "mock"), descriptors: Fixtures.all, uuid: nil))
        let e = RecentTargets.entry(for: lldbConfig(" /bin/app "), descriptors: Fixtures.all, uuid: "U")
        XCTAssertEqual(e?.path, "/bin/app")
        XCTAssertEqual(e?.uuid, "U")
    }

    func testRecentRows() {
        let rows = RecentTargetModel.make([entry("/Users/me/src/app"), entry("/k/kernel.elf", backend: "gdb")],
                                          states: ["gdb|/k/kernel.elf": .missing], descriptors: Fixtures.all,
                                          draft: lldbConfig("/Users/me/src/app"), home: "/Users/me")
        XCTAssertEqual(rows.map(\.fileName), ["app", "kernel.elf"])
        XCTAssertEqual(rows[0].detail, "~/src · LLDB")
        XCTAssertEqual(rows[0].directory, "~/src")
        XCTAssertEqual(rows[0].backendName, "LLDB")
        XCTAssertTrue(rows[0].isCurrent)
        XCTAssertEqual(rows[1].state, .missing)
        XCTAssertFalse(rows[1].isCurrent)
    }

    @MainActor
    func testStoreRecordsConnectsAndRestoresRecents() {
        let defaults = UserDefaults(suiteName: "archer-tests-\(UUID().uuidString)")!
        let registry = BackendRegistry()
        Fixtures.all.forEach(registry.register)
        let store = ConnectionStore(registry: registry, defaults: defaults)
        let missing = "/nonexistent-\(UUID().uuidString)/app"
        let config = lldbConfig(missing)

        store.handle(.connect(config), draft: .constant(config), onConnect: { _ in })
        XCTAssertEqual(store.recentTargets.map(\.path), [missing])

        let reloaded = ConnectionStore(registry: registry, defaults: defaults)
        XCTAssertEqual(reloaded.recentTargets.map(\.path), [missing], "kept across launches")
        Task { await reloaded.refreshRecentStates() }
        spin { !reloaded.recentStates.isEmpty }
        XCTAssertEqual(reloaded.recentStates[reloaded.recentTargets[0].id], .missing)

        var draft = TargetConnectionConfig(backendID: "mock")
        let binding = Binding(get: { draft }, set: { draft = $0 })
        reloaded.handle(.openRecent(reloaded.recentTargets[0].id), draft: binding, onConnect: { _ in })
        XCTAssertEqual(draft, config)
    }

    @MainActor
    func testStoreInspectionMatchesTheDraft() {
        let registry = BackendRegistry()
        Fixtures.all.forEach(registry.register)
        let store = ConnectionStore(registry: registry, defaults: UserDefaults(suiteName: "archer-tests-\(UUID().uuidString)")!)
        let config = lldbConfig("/nonexistent/app")
        Task { await store.inspect(config) }
        spin { store.inspection != nil }
        XCTAssertEqual(store.inspection?.request.path, "/nonexistent/app")
        XCTAssertNil(store.inspection?.info)
        XCTAssertEqual(store.assessment(for: config)?.summary, "File not found")
        XCTAssertNil(store.assessment(for: TargetConnectionConfig(backendID: "mock")))
        XCTAssertEqual(store.form(for: config, status: .disconnected).insight?.summary, "File not found")
    }
}
