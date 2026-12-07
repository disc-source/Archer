import XCTest
import Foundation
@testable import DebuggerCore

final class PathValidatorTests: XCTestCase {
    private var root: URL!
    private let fm = FileManager.default

    override func setUp() {
        root = fm.temporaryDirectory.appendingPathComponent("archer-cwd-\(UUID().uuidString)")
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.appendingPathComponent("locked").path)
        try? fm.removeItem(at: root)
    }

    private func severity(_ path: String) -> PathIssue.Severity? {
        PathValidator.directoryIssue(path)?.severity
    }

    func testEmptyAndValidFoldersPass() {
        XCTAssertNil(PathValidator.directoryIssue(""))
        XCTAssertNil(PathValidator.directoryIssue("   "))
        XCTAssertNil(PathValidator.directoryIssue(root.path))
    }

    func testRejectsTildeRelativeMissingAndFiles() {
        XCTAssertEqual(severity("~/work"), .error)
        XCTAssertEqual(severity("work/src"), .error)
        XCTAssertEqual(severity(root.appendingPathComponent("missing").path), .error)

        let file = root.appendingPathComponent("a.txt").path
        fm.createFile(atPath: file, contents: Data())
        XCTAssertEqual(PathValidator.directoryIssue(file)?.message, "This is a file, not a folder.")
    }

    func testFolderWithoutPermissionIsAnError() throws {
        let locked = root.appendingPathComponent("locked")
        try fm.createDirectory(at: locked, withIntermediateDirectories: true)
        try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
        guard getuid() != 0 else { return }   // root ignores permissions
        XCTAssertEqual(PathValidator.directoryIssue(locked.path)?.message, "No permission to open this folder.")
    }

    func testSurroundingSpacesAreAWarning() {
        XCTAssertEqual(severity(" \(root.path) "), .warning)
    }

    func testWorkingDirectoryCheckAndConnectGuard() throws {
        XCTAssertNil(TargetConnectionConfig().workingDirectoryCheck())
        XCTAssertNoThrow(try TargetConnectionConfig().requireUsableWorkingDirectory())

        let good = TargetConnectionConfig(workingDirectory: " \(root.path) ")
        XCTAssertEqual(good.effectiveWorkingDirectory, root.path)
        XCTAssertEqual(good.workingDirectoryCheck()?.passed, true)
        XCTAssertNoThrow(try good.requireUsableWorkingDirectory())

        let bad = TargetConnectionConfig(workingDirectory: "/no/such/archer/dir")
        XCTAssertEqual(bad.workingDirectoryCheck()?.passed, false)
        XCTAssertThrowsError(try bad.requireUsableWorkingDirectory())
    }

    func testOnlyTheSharedWorkingDirectoryFieldValidates() {
        guard case .path(let cwd) = ConnectionField.workingDirectory().kind else { return XCTFail("not a path") }
        XCTAssertTrue(cwd.validatesLocalDirectory)
        XCTAssertFalse(ConnectionPathSpec(browseTitle: "x").validatesLocalDirectory)
    }
}
