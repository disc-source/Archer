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
        XCTAssertEqual(GDBConnectionSettings.Field.port.refresh, .remoteDetails)
        XCTAssertEqual(GDBConnectionSettings.Field.symbolFilePath.derives,
                       [.parentDirectory(into: TargetConnectionConfig.CommonKey.workingDirectory),
                        .architecture(into: TargetConnectionConfig.CommonKey.architecture)])
        XCTAssertEqual(GDBConnectionSettings.targetFiles.formats, [.elf])
        XCTAssertEqual(GDBConnectionSettings.targetFiles.programFieldKey, "symbolFilePath")
        XCTAssertNotNil(GDBConnectionSettings.targetFiles.emptyProgramNote, "no symbol file is worth a word")
        XCTAssertTrue(GDBConnectionSettings.Field.port.sharesRow)
        XCTAssertEqual(GDBConnectionSettings.Field.sshTarget.visibleWhen,
                       ConnectionCondition("transport", isOneOf: [.string(GDBTransport.sshRemote.rawValue)]))
        guard case .path(let spec) = GDBConnectionSettings.Field.gdbBinaryPath.kind else { return XCTFail("not a path") }
        XCTAssertNotNil(spec.detect)
        XCTAssertEqual(GDBMI3Backend.descriptor.connectionFields, GDBConnectionSettings.fields)
    }

    func testParseInfoProcFromGdbserver() {
        let text = """
        process 4242
        cmdline = '/home/me/hello'
        cwd = '/home/me'
        exe = '/home/me/hello'

        """
        let parsed = GDBMI3Backend.parseInfoProc(text)
        XCTAssertEqual(parsed.exe, "/home/me/hello")
        XCTAssertEqual(parsed.cwd, "/home/me")
    }

    func testParseInfoProcHandlesTargetPrefixAndEmptyOutput() {
        let parsed = GDBMI3Backend.parseInfoProc("exe = 'target:/usr/bin/x'\n")
        XCTAssertEqual(parsed.exe, "/usr/bin/x")
        XCTAssertNil(parsed.cwd)
        // QEMU's gdbstub: no process information.
        let qemu = GDBMI3Backend.parseInfoProc("No current process: you must name one.\n")
        XCTAssertNil(qemu.exe)
        XCTAssertNil(qemu.cwd)
    }

    func testParseInfoFiles() {
        let text = """
        Symbols from "target:/home/me/hello".
        Remote target using gdb-specific protocol:
        """
        XCTAssertEqual(GDBMI3Backend.parseInfoFiles(text), "/home/me/hello")
        XCTAssertNil(GDBMI3Backend.parseInfoFiles("Remote target using gdb-specific protocol:\n"))
    }
}
