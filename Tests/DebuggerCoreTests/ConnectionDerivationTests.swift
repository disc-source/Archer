import XCTest
import Foundation
@testable import DebuggerCore

final class ConnectionDerivationTests: XCTestCase {
    private var root: URL!
    private let fm = FileManager.default

    override func setUp() {
        root = fm.temporaryDirectory.appendingPathComponent("archer-derive-\(UUID().uuidString)")
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? fm.removeItem(at: root)
    }

    private func touch(_ relative: String) -> String {
        let url = root.appendingPathComponent(relative)
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        fm.createFile(atPath: url.path, contents: Data())
        return url.path
    }

    private func mkdir(_ relative: String) -> String {
        let url = root.appendingPathComponent(relative)
        try? fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url.path
    }

    private let rules: [ConnectionDerivation] = [
        .parentDirectory(into: TargetConnectionConfig.CommonKey.workingDirectory),
        .adjacentDSYM(into: "dsymPath"),
    ]

    func testFillsEmptyFieldsFromAnExecutable() {
        let exe = touch("bin/hello")
        let dsym = mkdir("bin/hello.dSYM")
        let config = ConnectionDerivation.apply(rules, path: exe, to: TargetConnectionConfig(), overwrite: false)
        XCTAssertEqual(config.workingDirectory, URL(fileURLWithPath: exe).standardizedFileURL.deletingLastPathComponent().path)
        XCTAssertEqual(config["dsymPath"]?.string, URL(fileURLWithPath: dsym).standardizedFileURL.path)
    }

    func testKeepsValuesAlreadySetUnlessOverwriting() {
        let exe = touch("bin/hello")
        _ = mkdir("bin/hello.dSYM")
        let base = TargetConnectionConfig(workingDirectory: "/custom", settings: ["dsymPath": .string("/other.dSYM")])
        let kept = ConnectionDerivation.apply(rules, path: exe, to: base, overwrite: false)
        XCTAssertEqual(kept.workingDirectory, "/custom")
        XCTAssertEqual(kept["dsymPath"]?.string, "/other.dSYM")

        let replaced = ConnectionDerivation.apply(rules, path: exe, to: base, overwrite: true)
        XCTAssertNotEqual(replaced.workingDirectory, "/custom")
        XCTAssertTrue(replaced["dsymPath"]?.string?.hasSuffix("bin/hello.dSYM") == true)
    }

    func testFindsTheAppBundlesDSYM() {
        let exe = touch("build/Foo.app/Contents/MacOS/Foo")
        _ = mkdir("build/Foo.app.dSYM")
        let config = ConnectionDerivation.apply(rules, path: exe, to: TargetConnectionConfig(), overwrite: false)
        XCTAssertTrue(config["dsymPath"]?.string?.hasSuffix("build/Foo.app.dSYM") == true)
    }

    func testMissingFilesLeaveFieldsAlone() {
        let exe = touch("bin/nodsym")
        let base = TargetConnectionConfig(settings: ["dsymPath": .string("/keep.dSYM")])
        let config = ConnectionDerivation.apply(rules, path: exe, to: base, overwrite: true)
        XCTAssertEqual(config["dsymPath"]?.string, "/keep.dSYM")

        let nowhere = ConnectionDerivation.apply(rules, path: "/no/such/dir/x", to: TargetConnectionConfig(), overwrite: true)
        XCTAssertEqual(nowhere.workingDirectory, "")
        XCTAssertEqual(ConnectionDerivation.apply(rules, path: "  ", to: TargetConnectionConfig(), overwrite: true),
                       TargetConnectionConfig())
    }

    func testFieldDefaultsHaveNoDerivationsOrRefresh() {
        let field = ConnectionField(key: "k", label: "K", kind: .text, defaultValue: .string(""))
        XCTAssertTrue(field.derives.isEmpty)
        XCTAssertNil(field.refresh)
    }
}
