import XCTest
import DebuggerCore
@testable import BackendGDBMI3

final class GDBConnectionSettingsTests: XCTestCase {
    func testDefaults() {
        let gdb = GDBConnectionSettings(TargetConnectionConfig(backendID: "gdb-mi3"))
        XCTAssertEqual(gdb.transport, .remoteTCP)
        XCTAssertEqual(gdb.host, "127.0.0.1")
        XCTAssertEqual(gdb.port, 1234)
        XCTAssertEqual(gdb.gdbBinaryPath, GDBPathDetector.defaultPath())
        XCTAssertFalse(gdb.useExtendedRemote)
        XCTAssertNil(gdb.symbolTextOffset)
    }

    func testReadsSavedValues() throws {
        // Same keys and transport strings as configs saved before the settings moved here.
        let json = #"{"backendID":"gdb-mi3","transport":"SSH Remote GDB","sshTarget":"me@vm","host":"10.0.0.2","port":2331,"useExtendedRemote":true,"symbolFilePath":"/k.elf","symbolTextOffset":"0x8000"}"#
        let gdb = GDBConnectionSettings(try JSONDecoder().decode(TargetConnectionConfig.self, from: Data(json.utf8)))
        XCTAssertEqual(gdb.transport, .sshRemote)
        XCTAssertEqual(gdb.sshTarget, "me@vm")
        XCTAssertEqual(gdb.host, "10.0.0.2")
        XCTAssertEqual(gdb.port, 2331)
        XCTAssertTrue(gdb.useExtendedRemote)
        XCTAssertEqual(gdb.symbolFilePath, "/k.elf")
        XCTAssertEqual(gdb.symbolTextOffset, Address(0x8000))

        // Transports of other backends (old shared field) fall back to TCP.
        let local = TargetConnectionConfig(settings: ["transport": .string("Local Executable")])
        XCTAssertEqual(GDBConnectionSettings(local).transport, .remoteTCP)
    }

    func testFormFields() {
        XCTAssertEqual(GDBConnectionSettings.fields.map(\.key), [
            "transport", "gdbBinaryPath", "sshTarget", "host", "port", "symbolFilePath", "workingDirectory",
            "architecture", "disassemblySyntax", "useExtendedRemote",
        ])
        XCTAssertEqual(GDBConnectionSettings.Field.symbolFilePath.derives,
                       [.parentDirectory(into: TargetConnectionConfig.CommonKey.workingDirectory)])
        XCTAssertTrue(GDBConnectionSettings.Field.port.sharesRow)
        XCTAssertEqual(GDBConnectionSettings.Field.sshTarget.visibleWhen,
                       ConnectionCondition("transport", isOneOf: [.string(GDBTransport.sshRemote.rawValue)]))
        guard case .path(let spec) = GDBConnectionSettings.Field.gdbBinaryPath.kind else { return XCTFail("not a path") }
        XCTAssertNotNil(spec.detect)
        XCTAssertEqual(GDBMI3Backend.descriptor.connectionFields, GDBConnectionSettings.fields)
    }
}
