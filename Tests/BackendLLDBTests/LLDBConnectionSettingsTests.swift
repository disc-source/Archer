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
                       ["executablePath", "executableArgs", "workingDirectory", "lldbBinaryPath", "stopOnEntry"])
        guard case .path(let spec) = LLDBConnectionSettings.fields[2].kind else { return XCTFail("not a path") }
        XCTAssertEqual(spec.selects, .directory)
        XCTAssertEqual(LLDBBackend.descriptor.iconName, "apple.terminal")
    }
}
