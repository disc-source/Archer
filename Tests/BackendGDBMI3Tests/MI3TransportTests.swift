import XCTest
import DebuggerCore
@testable import BackendGDBMI3

final class MI3TransportTests: XCTestCase {
    /// A stand-in gdb: answers `monitor` on both target (`@`) and console (`~`) streams, as
    /// gdb versions differ there, prints one console line for `emit`, and `^done` for anything.
    private static let fakeGDB = #"""
    #!/bin/sh
    while IFS= read -r line; do
      tok=$(printf '%s' "$line" | sed 's/[^0-9].*//')
      case "$line" in
        *monitor*) printf '@"target-reply\\n"\n~"console-reply\\n"\n%s^done\n' "$tok" ;;
        *emit*) printf '~"forwarded\\n"\n%s^done\n' "$tok" ;;
        *) printf '%s^done\n' "$tok" ;;
      esac
    done
    """#

    private final class Box: @unchecked Sendable {
        var captured = ""
        var firstRecord: MI3Record?
        var error: Error?
    }

    func testCapturedOutputGoesToTheCallerNotTheConsole() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let script = dir.appendingPathComponent("fake-gdb")
        try Self.fakeGDB.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        let box = Box()
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            let transport = MI3Transport()
            do {
                try await transport.start(executable: script.path, arguments: [], workingDirectory: nil)
                let resp = try await transport.send("-interpreter-exec console \"monitor info mem\"", captureConsole: true)
                box.captured = resp.capturedConsole
                _ = try await transport.send("-interpreter-exec console \"emit\"")
                var records = transport.records.makeAsyncIterator()
                box.firstRecord = await records.next()
            } catch {
                box.error = error
            }
            await transport.stop()
            done.signal()
        }
        XCTAssertEqual(done.wait(timeout: .now() + 5), .success, "fake gdb timed out")
        XCTAssertNil(box.error)
        XCTAssertEqual(box.captured, "target-reply\nconsole-reply\n")
        // The monitor reply was not forwarded: the first record is the uncaptured command's line.
        XCTAssertEqual(box.firstRecord, .consoleStream("forwarded\n"))
    }

    func testWireTrafficCapabilityFollowsTheLaunchFlag() {
        XCTAssertFalse(GDBMI3Backend(logTraffic: false).capabilities.contains(.wireTrafficLog))
        XCTAssertTrue(GDBMI3Backend(logTraffic: true).capabilities.contains(.wireTrafficLog))
        XCTAssertTrue(GDBMI3Backend.descriptor(logTraffic: true).capabilities.contains(.wireTrafficLog))
        XCTAssertFalse(GDBMI3Backend.descriptor.capabilities.contains(.wireTrafficLog))
    }
}
