import XCTest
import DebuggerCore
@testable import BackendLLDB

final class LLDBConnectionSettingsTests: XCTestCase {
    func testDefaults() {
        let lldb = LLDBConnectionSettings(TargetConnectionConfig(backendID: "lldb-dap"))
        XCTAssertTrue(lldb.stopOnEntry)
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
                       ["executablePath", "executableArgs", "dsymPath", "workingDirectory", "lldbBinaryPath", "stopOnEntry"])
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
