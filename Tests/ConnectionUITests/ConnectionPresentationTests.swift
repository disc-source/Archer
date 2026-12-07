import XCTest
import DebuggerCore
@testable import ConnectionUI

final class ConnectionPresentationTests: XCTestCase {
    private func descriptor(_ id: String, icon: String = "network", fields: [ConnectionField] = []) -> BackendDescriptor {
        BackendDescriptor(id: id, displayName: id.uppercased(), subtitle: "sub \(id)", capabilities: [],
                          iconName: icon, connectionFields: fields, factory: { fatalError("unused") })
    }

    // A backend shaped like GDB: a transport choice gating an SSH field, host + port on one row,
    // and the shared architecture / x86-only syntax pickers.
    private let transport = ConnectionField(
        key: "transport", label: "Transport",
        kind: .choice([ConnectionChoice("tcp", title: "TCP"), ConnectionChoice("ssh", title: "SSH")]),
        defaultValue: .string("tcp")
    )
    private let ssh = ConnectionField(
        key: "sshTarget", label: "SSH", kind: .text, defaultValue: .string(""),
        visibleWhen: ConnectionCondition("transport", isOneOf: [.string("ssh")])
    )
    private let host = ConnectionField(key: "host", label: "Host", kind: .text, defaultValue: .string("127.0.0.1"))
    private let port = ConnectionField(key: "port", label: "Port", kind: .number, defaultValue: .int(1234), sharesRow: true)
    private var remoteFields: [ConnectionField] {
        [transport, ssh, host, port, .architecture([.aarch64, .x86_64]), .x86DisassemblySyntax]
    }

    private func keys(_ model: ConnectionFormModel) -> [[String]] {
        model.rows.map { $0.fields.map(\.key) }
    }

    func testFieldLabelSplitsOffItsParenthetical() {
        XCTAssertEqual(ConnectionFieldLabel("Working Directory (optional)"),
                       ConnectionFieldLabel(title: "Working Directory", hint: "optional"))
        XCTAssertEqual(ConnectionFieldLabel("Run to (blank: by language, e.g. main, /^app::main$/)").hint,
                       "blank: by language, e.g. main, /^app::main$/")
        XCTAssertEqual(ConnectionFieldLabel("Transport"), ConnectionFieldLabel(title: "Transport", hint: nil))
        XCTAssertEqual(ConnectionFieldLabel("Architecture(x)").hint, nil, "needs a space before the parenthesis")
        XCTAssertEqual(ConnectionFieldLabel("(optional)").title, "(optional)", "never leaves an empty title")
    }

    func testBackendCards() {
        let cards = BackendCardModel.make(descriptors: [descriptor("mock", icon: "testtube.2"), descriptor("gdb")], selectedID: "gdb")
        XCTAssertEqual(cards.map(\.id), ["mock", "gdb"])
        XCTAssertEqual(cards.map(\.isSelected), [false, true])
        XCTAssertEqual(cards.map(\.iconName), ["testtube.2", "network"])
        XCTAssertEqual(cards[1].displayName, "GDB")
        XCTAssertEqual(cards[1].subtitle, "sub gdb")
    }

    func testSelectingBackendKeepsEverySetting() {
        let base = TargetConnectionConfig(backendID: "gdb", architecture: .x86_64, settings: ["fixtureID": .string("f"), "host": .string("h")])
        let mock = ConnectionConfigEditor.selectingBackend("mock", in: base)
        XCTAssertEqual(mock.backendID, "mock")
        XCTAssertEqual(mock.settings, base.settings)
        XCTAssertEqual(mock.architecture, .x86_64)
    }

    func testFormShowsTheSelectedBackendsFields() {
        let descriptors = [descriptor("mock"), descriptor("remote", fields: remoteFields)]
        let result = ConnectionTestResult(success: true, summary: "OK", checks: [])
        let remote = ConnectionFormModel.make(descriptors: descriptors, config: TargetConnectionConfig(backendID: "remote"), testResult: result)
        XCTAssertEqual(remote.backendID, "remote")
        XCTAssertEqual(remote.testResult, result)
        // SSH hidden (TCP by default), host and port share a row, syntax hidden for AArch64.
        XCTAssertEqual(keys(remote), [["transport"], ["host", "port"], ["architecture"]])

        XCTAssertTrue(ConnectionFormModel.make(descriptors: descriptors, config: TargetConnectionConfig(backendID: "mock"), testResult: nil).rows.isEmpty)
        XCTAssertTrue(ConnectionFormModel.make(descriptors: descriptors, config: TargetConnectionConfig(backendID: "gone"), testResult: nil).rows.isEmpty)
    }

    func testConditionalFieldsFollowTheDraft() {
        let descriptors = [descriptor("remote", fields: remoteFields)]
        let config = TargetConnectionConfig(backendID: "remote", architecture: .x86_64)
            .setting(transport, to: .string("ssh"))
        let model = ConnectionFormModel.make(descriptors: descriptors, config: config, testResult: nil)
        XCTAssertEqual(keys(model), [["transport"], ["sshTarget"], ["host", "port"], ["architecture"], ["disassemblySyntax"]])
    }

    func testRowStartsFreshWhenFirstFieldIsHidden() {
        let hiddenLead = ConnectionField(key: "a", label: "A", kind: .text, defaultValue: .string(""),
                                         visibleWhen: ConnectionCondition("never", isOneOf: [.bool(true)]))
        let follower = ConnectionField(key: "b", label: "B", kind: .text, defaultValue: .string(""), sharesRow: true)
        XCTAssertEqual(ConnectionFormModel.rows(for: [hiddenLead, follower], config: TargetConnectionConfig()).map { $0.fields.map(\.key) }, [["b"]])
    }

    func testChoiceImpliesOtherSettings() {
        let fixture = ConnectionField(
            key: "fixtureID", label: "Fixture",
            kind: .choice([
                ConnectionChoice("arm", title: "ARM", implies: ["architecture": .string(TargetArchitecture.aarch64.rawValue)]),
                ConnectionChoice("x86", title: "x86", implies: ["architecture": .string(TargetArchitecture.x86_64.rawValue)]),
            ]),
            defaultValue: .string("arm")
        )
        let x86 = TargetConnectionConfig().setting(fixture, to: .string("x86"))
        XCTAssertEqual(x86.string(fixture), "x86")
        XCTAssertEqual(x86.architecture, .x86_64)
        XCTAssertEqual(x86.setting(fixture, to: .string("arm")).architecture, .aarch64)
        XCTAssertEqual(x86.setting(fixture, to: .string("other")).architecture, .x86_64)   // no option, no implication
    }

    func testControlsPerStatus() {
        let idle = ConnectionControlsModel(status: .disconnected, isTesting: false)
        XCTAssertFalse(idle.isBusy)
        XCTAssertNil(idle.errorMessage)

        XCTAssertTrue(ConnectionControlsModel(status: .disconnected, isTesting: true).isBusy)

        let connecting = ConnectionControlsModel(status: .connecting, isTesting: false)
        XCTAssertTrue(connecting.isConnecting)
        XCTAssertTrue(connecting.isBusy)

        XCTAssertEqual(ConnectionControlsModel(status: .error("Timed out"), isTesting: false).errorMessage, "Timed out")
    }

    func testApplyingDerivationsUsesTheFieldsPath() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("archer-form-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let exe = dir.appendingPathComponent("hello").path
        FileManager.default.createFile(atPath: exe, contents: Data())

        let field = ConnectionField(key: "exe", label: "Exe", kind: .text, defaultValue: .string(""),
                                    derives: [.parentDirectory(into: TargetConnectionConfig.CommonKey.workingDirectory)])
        let base = TargetConnectionConfig(workingDirectory: "/kept", settings: ["exe": .string(exe)])
        XCTAssertEqual(ConnectionConfigEditor.applyingDerivations(of: field, in: base, overwrite: false).workingDirectory, "/kept")
        let refreshed = ConnectionConfigEditor.applyingDerivations(of: field, in: base, overwrite: true)
        XCTAssertEqual(refreshed.workingDirectory, URL(fileURLWithPath: exe).standardizedFileURL.deletingLastPathComponent().path)
        // A field without rules leaves the config untouched.
        XCTAssertEqual(ConnectionConfigEditor.applyingDerivations(of: host, in: base, overwrite: true), base)
    }

    func testApplyingFetchedUpdates() {
        let config = ConnectionConfigEditor.applying(
            ["symbolFilePath": .string("/k.elf"), TargetConnectionConfig.CommonKey.workingDirectory: .string("/w")],
            to: TargetConnectionConfig(backendID: "gdb")
        )
        XCTAssertEqual(config["symbolFilePath"]?.string, "/k.elf")
        XCTAssertEqual(config.workingDirectory, "/w")
        XCTAssertEqual(config.backendID, "gdb")
    }

    func testFormReportsWorkingDirectoryIssues() {
        let descriptors = [descriptor("remote", fields: [host, .workingDirectory()])]
        let missing = TargetConnectionConfig(backendID: "remote", workingDirectory: "/no/such/archer/dir")
        let model = ConnectionFormModel.make(descriptors: descriptors, config: missing, testResult: nil)
        XCTAssertEqual(model.pathIssues["workingDirectory"]?.severity, .error)
        XCTAssertNil(model.pathIssues["host"])

        let fine = TargetConnectionConfig(backendID: "remote", workingDirectory: NSTemporaryDirectory())
        XCTAssertTrue(ConnectionFormModel.make(descriptors: descriptors, config: fine, testResult: nil).pathIssues.isEmpty)
        let empty = TargetConnectionConfig(backendID: "remote")
        XCTAssertTrue(ConnectionFormModel.make(descriptors: descriptors, config: empty, testResult: nil).pathIssues.isEmpty)
    }

    func testDetailsFetchIsBlockedWhileConnectedOrFetching() {
        XCTAssertTrue(ConnectionDetailsModel(status: .disconnected, isFetching: false, result: nil).canFetch)
        XCTAssertFalse(ConnectionDetailsModel(status: .running, isFetching: false, result: nil).canFetch)
        XCTAssertFalse(ConnectionDetailsModel(status: .disconnected, isFetching: true, result: nil).canFetch)
        let model = ConnectionFormModel.make(descriptors: [], config: TargetConnectionConfig(), testResult: nil)
        XCTAssertEqual(model.details, ConnectionDetailsModel())
    }
}
