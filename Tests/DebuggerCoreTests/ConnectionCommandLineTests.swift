import XCTest
@testable import DebuggerCore

final class ConnectionCommandLineTests: XCTestCase {
    // A mock-like backend whose fixture implies an architecture, and a remote one with
    // host / port / a toggle and its own (narrower) architecture list.
    private let fixture = ConnectionField(
        key: "fixtureID", label: "Fixture",
        kind: .choice([
            ConnectionChoice("arm", title: "ARM", implies: ["architecture": .string(TargetArchitecture.aarch64.rawValue)]),
            ConnectionChoice("x86", title: "x86", implies: ["architecture": .string(TargetArchitecture.x86_64.rawValue)]),
        ]),
        defaultValue: .string("arm"), flag: "fixture"
    )
    private let host = ConnectionField(key: "host", label: "Host", kind: .text, defaultValue: .string("127.0.0.1"))
    private let port = ConnectionField(key: "port", label: "Port", kind: .number, defaultValue: .int(1234))
    private let extended = ConnectionField(key: "useExtendedRemote", label: "Extended", kind: .toggle, defaultValue: .bool(false))
    private let transport = ConnectionField(
        key: "transport", label: "Transport",
        kind: .choice([ConnectionChoice("Remote TCP", title: "Remote TCP", aliases: ["tcp"]),
                       ConnectionChoice("SSH Remote", title: "SSH Remote", aliases: ["ssh"])]),
        defaultValue: .string("Remote TCP")
    )

    private var commandLine: ConnectionCommandLine {
        ConnectionCommandLine(descriptors: [
            descriptor("mock", [fixture]),
            descriptor("gdb-mi3", [transport, host, port, .architecture([.aarch64, .x86_64]), extended]),
        ])
    }

    private func descriptor(_ id: String, _ fields: [ConnectionField]) -> BackendDescriptor {
        BackendDescriptor(id: id, displayName: id.uppercased(), subtitle: "", capabilities: [],
                          connectionFields: fields, factory: { fatalError("unused") })
    }

    private func parse(_ args: String..., backend: String = "mock") throws -> LaunchOptions {
        try commandLine.parse(args, defaultBackendID: backend)
    }

    private func error(_ args: String..., backend: String = "mock") -> CommandLineError? {
        do {
            _ = try commandLine.parse(args, defaultBackendID: backend)
            return nil
        } catch {
            return error as? CommandLineError
        }
    }

    func testFlagsDefaultToTheKeyInKebabCase() {
        XCTAssertEqual(ConnectionField.kebabCase("gdbBinaryPath"), "gdb-binary-path")
        XCTAssertEqual(ConnectionField.kebabCase("fixtureID"), "fixture-id")
        XCTAssertEqual(ConnectionField.kebabCase("host"), "host")
        XCTAssertEqual(port.flag, "port")
        XCTAssertEqual(ConnectionField.architecture([.aarch64]).flag, "arch")
        XCTAssertEqual(ConnectionField.x86DisassemblySyntax.flag, "syntax")
        XCTAssertEqual(ConnectionField.workingDirectory().flag, "cwd")
    }

    func testHelpWinsOverEverythingElse() throws {
        XCTAssertTrue(try parse("--bogus", "-h").showHelp)
        XCTAssertTrue(try parse("--help").showHelp)
        XCTAssertFalse(try parse().showHelp)
    }

    func testBackendByIdOrPrefixIgnoringCase() throws {
        XCTAssertEqual(try parse("--backend", "MOCK").backendID, "mock")
        XCTAssertEqual(try parse("-b", "gdb").backendID, "gdb-mi3")
        XCTAssertEqual(try parse("--backend=gdb-mi3").backendID, "gdb-mi3")
        XCTAssertNil(try parse().backendID)
        XCTAssertEqual(error("--backend", "lldb"), .unknownBackend("lldb", known: ["mock", "gdb-mi3"]))
        XCTAssertEqual(error("--backend"), .missingValue("--backend"))
    }

    func testSettingsAreReadAgainstTheChosenBackend() throws {
        let options = try parse("--host", "10.0.0.2", "--port=9000", "--transport", "SSH", "--use-extended-remote", "-b", "gdb")
        let config = options.apply(to: TargetConnectionConfig(backendID: "mock"))
        XCTAssertEqual(config.backendID, "gdb-mi3")
        XCTAssertEqual(config.string(host), "10.0.0.2")
        XCTAssertEqual(config.int(port), 9000)
        XCTAssertEqual(config.string(transport), "SSH Remote")
        XCTAssertTrue(config.bool(extended))

        // Without --backend, the saved backend's settings apply.
        XCTAssertEqual(try parse("--port", "1", backend: "gdb-mi3").apply(to: TargetConnectionConfig()).int(port), 1)
    }

    func testTogglesTakeNoSeparateValue() throws {
        let config = TargetConnectionConfig(backendID: "gdb-mi3", settings: ["useExtendedRemote": .bool(true)])
        XCTAssertFalse(try parse("--no-use-extended-remote", backend: "gdb-mi3").apply(to: config).bool(extended))
        XCTAssertFalse(try parse("--use-extended-remote=off", backend: "gdb-mi3").apply(to: config).bool(extended))
        XCTAssertTrue(try parse("--use-extended-remote=yes", backend: "gdb-mi3").apply(to: config).bool(extended))
        XCTAssertEqual(error("--use-extended-remote=maybe", backend: "gdb-mi3"),
                       .invalidValue("--use-extended-remote", "maybe", expected: "true or false"))
    }

    func testSharedTargetSettingsWorkForEveryBackend() throws {
        let config = try parse("--arch", "i386", "--syntax=AT&T", "--cwd", "/src").apply(to: TargetConnectionConfig())
        XCTAssertEqual(config.architecture, .x86_32)
        XCTAssertEqual(config.disassemblySyntax, .att)
        XCTAssertEqual(config.workingDirectory, "/src")

        // A backend's own architecture list replaces the shared one.
        XCTAssertEqual(error("--arch", "riscv64", backend: "gdb-mi3"),
                       .invalidValue("--arch", "riscv64", expected: "one of aarch64, x86_64"))
        XCTAssertEqual(try parse("--arch", "arm64", backend: "gdb-mi3").apply(to: TargetConnectionConfig(architecture: .x86_64)).architecture,
                       .aarch64)
    }

    func testExplicitSettingsBeatImpliedOnesInAnyOrder() throws {
        let base = TargetConnectionConfig()
        XCTAssertEqual(try parse("--fixture", "x86").apply(to: base).architecture, .x86_64)
        XCTAssertEqual(try parse("--fixture", "x86", "--arch", "aarch64").apply(to: base).architecture, .aarch64)
        XCTAssertEqual(try parse("--arch", "aarch64", "--fixture", "x86").apply(to: base).architecture, .aarch64)
    }

    func testErrors() {
        XCTAssertEqual(error("--bogus"), .unknownOption("--bogus"))
        XCTAssertEqual(error("--port", "1"), .optionNotForBackend("--port", backend: "mock", owners: ["gdb-mi3"]))
        XCTAssertEqual(error("--no-use-extended-remote"), .optionNotForBackend("--no-use-extended-remote", backend: "mock", owners: ["gdb-mi3"]))
        XCTAssertEqual(error("--no-fixture"), .unknownOption("--no-fixture"))
        XCTAssertEqual(error("--port", "x", backend: "gdb-mi3"), .invalidValue("--port", "x", expected: "a whole number"))
        XCTAssertEqual(error("--fixture", "riscv"), .invalidValue("--fixture", "riscv", expected: "one of arm, x86"))
        XCTAssertEqual(error("--host", backend: "gdb-mi3"), .missingValue("--host"))
        XCTAssertEqual(error("--host", "--port", "1", backend: "gdb-mi3"), .missingValue("--host"))
    }

    func testLogTrafficIsALaunchOnlySwitch() throws {
        XCTAssertFalse(try parse().logTraffic)
        let options = try parse("--log-traffic", "--fixture", "x86")
        XCTAssertTrue(options.logTraffic)
        XCTAssertEqual(options.settings.map(\.field.key), ["fixtureID"])
        // Not a connection setting: nothing about it is stored in the config.
        XCTAssertNil(options.apply(to: TargetConnectionConfig()).settings["logTraffic"])
        XCTAssertTrue(commandLine.usage().contains("--log-traffic"))
    }

    func testMockIsALaunchOnlySwitch() throws {
        XCTAssertFalse(try parse().enableMock)
        let options = try parse("--mock", "--fixture", "x86")
        XCTAssertTrue(options.enableMock)
        XCTAssertEqual(options.settings.map(\.field.key), ["fixtureID"])
        XCTAssertNil(options.apply(to: TargetConnectionConfig()).settings["enableMock"])
        XCTAssertTrue(commandLine.usage().contains("--mock"))
    }

    func testRegisteringAnExistingBackendReplacesItInPlace() {
        let registry = BackendRegistry()
        registry.register(descriptor("mock", []))
        registry.register(descriptor("gdb-mi3", []))
        registry.register(descriptor("mock", [fixture]))
        XCTAssertEqual(registry.allDescriptors().map(\.id), ["mock", "gdb-mi3"])
        XCTAssertEqual(registry.allDescriptors()[0].connectionFields, [fixture])
    }

    func testAppKitArgumentsPassThrough() throws {
        let options = try parse("-NSDocumentRevisionsDebugMode", "YES", "--fixture", "x86")
        XCTAssertEqual(options.settings, [LaunchSetting(field: fixture, value: .string("x86"))])
    }

    func testUsageListsEachBackendsOptions() {
        let usage = commandLine.usage(executable: "app")
        XCTAssertTrue(usage.hasPrefix("Usage: app [options]"))
        XCTAssertTrue(usage.contains("Debugger backend: mock, gdb-mi3"))
        XCTAssertTrue(usage.contains("MOCK (--backend mock):"))
        XCTAssertTrue(usage.contains("--fixture <arm|x86>"))
        XCTAssertTrue(usage.contains("--transport <tcp|ssh>"))
        XCTAssertTrue(usage.contains("--port <n>"))
        XCTAssertTrue(usage.contains("Port (default 1234)"))
        XCTAssertTrue(usage.contains("--[no-]use-extended-remote"))
        XCTAssertTrue(usage.contains("--cwd <dir>"))
        // The backend's own architecture list is covered by the shared --arch, listed once.
        XCTAssertEqual(usage.components(separatedBy: "--arch ").count - 1, 1)
    }
}
