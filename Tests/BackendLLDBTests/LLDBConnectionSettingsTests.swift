import XCTest
import DebuggerCore
@testable import BackendLLDB

final class LLDBConnectionSettingsTests: XCTestCase {
    func testDefaults() {
        let lldb = LLDBConnectionSettings(TargetConnectionConfig(backendID: "lldb-dap"))
        XCTAssertTrue(lldb.stopOnEntry)
        XCTAssertTrue(lldb.stopAtMain)
        XCTAssertEqual(lldb.lldbBinaryPath, LLDBPathDetector.defaultPath())
        XCTAssertEqual(lldb.programPath, "")
    }

    func testProgramPathFallsBackToSymbolFile() {
        var config = TargetConnectionConfig(settings: ["symbolFilePath": .string(" /k.elf ")])
        XCTAssertEqual(LLDBConnectionSettings(config).programPath, "/k.elf")
        config["executablePath"] = .string("/bin/hello")
        XCTAssertEqual(LLDBConnectionSettings(config).programPath, "/bin/hello")
    }

    func testFormFields() {
        XCTAssertEqual(LLDBConnectionSettings.fields.map(\.key),
                       ["executablePath", "executableArgs", "dsymPath", "workingDirectory", "lldbBinaryPath", "stopOnEntry", "stopAtMain", "runTo"])
        guard case .path(let dsym) = LLDBConnectionSettings.fields[2].kind else { return XCTFail("not a path") }
        XCTAssertEqual(dsym.selects, .fileOrBundle)
        guard case .path(let spec) = LLDBConnectionSettings.fields[3].kind else { return XCTFail("not a path") }
        XCTAssertEqual(spec.selects, .directory)
        XCTAssertEqual(LLDBBackend.descriptor.iconName, "apple.terminal")
        XCTAssertTrue(LLDBBackend.descriptor.capabilities.contains(.debugSymbolLoading))
        let exe = LLDBConnectionSettings.Field.executablePath
        XCTAssertEqual(exe.refresh, .derivations)
        XCTAssertEqual(exe.derives, [
            .parentDirectory(into: TargetConnectionConfig.CommonKey.workingDirectory),
            .adjacentDSYM(into: LLDBConnectionSettings.Field.dsymPath.key),
        ])
    }

    func testStopAtMainCanBeTurnedOff() {
        let config = TargetConnectionConfig(settings: ["stopAtMain": .bool(false)])
        XCTAssertFalse(LLDBConnectionSettings(config).stopAtMain)
    }

    func testRustRunsToTheCrateMainWithoutSkippingThePrologue() {
        XCTAssertEqual(LLDBBackend.mainBreakpointCommands(
            entries: ProgramLanguage.rust.entryFunctions, language: .rust, executableName: "my sort"), [
            "breakpoint set --func-regex \"^[A-Za-z_][A-Za-z0-9_]*::main$\" --shlib \"my sort\" --skip-prologue false --one-shot true",
            "breakpoint set --name \"main\" --skip-prologue false --one-shot true",
        ])
    }

    func testOtherLanguagesRunToTheirMain() {
        XCTAssertEqual(LLDBBackend.mainBreakpointCommands(entries: ProgramLanguage.c.entryFunctions, language: .c, executableName: "p"),
                       ["breakpoint set --name \"main\" --one-shot true"])
        XCTAssertEqual(LLDBBackend.mainBreakpointCommands(entries: ProgramLanguage.go.entryFunctions, language: .go, executableName: "p"),
                       ["breakpoint set --name \"main.main\" --one-shot true", "breakpoint set --name \"main\" --one-shot true"])
    }

    func testFirstStopFollowsTheToggles() {
        func stop(_ settings: [String: ConnectionValue], _ language: ProgramLanguage?) -> FirstStop {
            LLDBConnectionSettings(TargetConnectionConfig(settings: settings)).firstStop(language: language)
        }
        XCTAssertEqual(stop([:], .rust), .functions(ProgramLanguage.rust.entryFunctions, fromSetting: false))
        XCTAssertEqual(stop([:], nil), .functions(["main"], fromSetting: false))
        XCTAssertEqual(stop(["runTo": .string("a, b")], .rust), .functions(["a", "b"], fromSetting: true))
        XCTAssertEqual(stop(["stopAtMain": .bool(false)], .rust), .entryPoint)
        XCTAssertEqual(stop(["stopOnEntry": .bool(false)], .rust), .none)
        XCTAssertEqual(LLDBConnectionSettings.targetFiles.firstStop?(TargetConnectionConfig(settings: [:]), .go),
                       .functions(["main.main", "main"], fromSetting: false))
    }

    func testRunToListIsSplitAndTrimmed() {
        let config = TargetConnectionConfig(settings: ["runTo": .string(" app::start , ,/^x::main$/ ")])
        XCTAssertEqual(LLDBConnectionSettings(config).runTo, ["app::start", "/^x::main$/"])
        XCTAssertEqual(LLDBConnectionSettings(TargetConnectionConfig(backendID: "lldb-dap")).runTo, [])
    }

    /// Replies as lldb-dap's `breakpoint set` gives them.
    func testParsesBreakpointSetReply() {
        XCTAssertEqual(LLDBBackend.parseBreakpointSet(
            "Breakpoint 1: where = prog`main + 24 at main.c:6:13, address = 0x0000000100000498\n"), .resolved(id: 1))
        XCTAssertEqual(LLDBBackend.parseBreakpointSet("Breakpoint 4: 3 locations.\n"), .resolved(id: 4))
        XCTAssertEqual(LLDBBackend.parseBreakpointSet(
            "Breakpoint 2: no locations (pending).\nWARNING:  Unable to resolve breakpoint to any actual locations.\n"),
            .pending(id: 2))
        XCTAssertNil(LLDBBackend.parseBreakpointSet("error: invalid command"))
    }

    func testDsymPathIsTrimmed() {
        let config = TargetConnectionConfig(settings: ["dsymPath": .string("  /b/hello.dSYM \n")])
        XCTAssertEqual(LLDBConnectionSettings(config).dsymPath, "/b/hello.dSYM")
        XCTAssertEqual(LLDBConnectionSettings(TargetConnectionConfig(backendID: "lldb-dap")).dsymPath, "")
    }

    func testAddSymbolsCommandQuotesPath() {
        XCTAssertEqual(LLDBBackend.addSymbolsCommand(path: "/b/My \"App\".dSYM"),
                       #"target symbols add "/b/My \"App\".dSYM""#)
    }

    func testModuleNameForSymbolFile() throws {
        XCTAssertEqual(LLDBBackend.moduleName(forSymbolFile: "/b/kernel.elf"), "kernel.elf")
        XCTAssertEqual(LLDBBackend.moduleName(forSymbolFile: "/missing/Foo.app.dSYM"), "Foo")

        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let dwarf = root.appendingPathComponent("Bar.app.dSYM/Contents/Resources/DWARF")
        try FileManager.default.createDirectory(at: dwarf, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: dwarf.appendingPathComponent("BarExec").path, contents: Data())
        XCTAssertEqual(LLDBBackend.moduleName(forSymbolFile: root.appendingPathComponent("Bar.app.dSYM").path), "BarExec")
    }
}

final class LLDBCapabilitiesTests: XCTestCase {
    func testWireTrafficCapabilityFollowsTheLaunchFlag() {
        XCTAssertFalse(LLDBBackend(logTraffic: false).capabilities.contains(.wireTrafficLog))
        XCTAssertTrue(LLDBBackend(logTraffic: true).capabilities.contains(.wireTrafficLog))
        XCTAssertTrue(LLDBBackend.descriptor(logTraffic: true).capabilities.contains(.wireTrafficLog))
    }
}

final class LLDBOutputRoutingTests: XCTestCase {
    func testProgramOutputGoesToTheConsoleAndAdapterStderrToLogs() {
        XCTAssertEqual(LLDBBackend.consoleStream(forOutputCategory: "stdout"), .target)
        XCTAssertEqual(LLDBBackend.consoleStream(forOutputCategory: "stderr"), .target, "the program's stderr")
        XCTAssertEqual(LLDBBackend.consoleStream(forOutputCategory: DAPTransport.adapterStderrCategory), .log)
        XCTAssertEqual(LLDBBackend.consoleStream(forOutputCategory: "important"), .log)
        XCTAssertEqual(LLDBBackend.consoleStream(forOutputCategory: "wire"), .wire)
        XCTAssertEqual(LLDBBackend.consoleStream(forOutputCategory: "console"), .debugger)
        XCTAssertEqual(LLDBBackend.consoleStream(forOutputCategory: nil), .debugger)
        XCTAssertNil(LLDBBackend.consoleStream(forOutputCategory: "telemetry"))
    }
}
