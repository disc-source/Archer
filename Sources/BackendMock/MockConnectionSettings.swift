import DebuggerCore

/// The mock backend's connection settings: which canned kernel scenario to run.
public enum MockConnectionSettings {
    /// Picking a fixture also selects the architecture it runs on.
    public static let fixture = ConnectionField(
        key: "fixtureID", label: "Mock Kernel Fixture",
        kind: .choice([
            ConnectionChoice(MockKernelFixtures.aarch64KernelBoot.id, title: "QEMU AArch64 Kernel (MMU Page Table Setup)",
                             implies: [TargetConnectionConfig.CommonKey.architecture: .string(TargetArchitecture.aarch64.rawValue)]),
            ConnectionChoice(MockKernelFixtures.x86_64KernelPaging.id, title: "QEMU x86-64 Kernel (Page Fault Handler)",
                             implies: [TargetConnectionConfig.CommonKey.architecture: .string(TargetArchitecture.x86_64.rawValue)]),
        ]),
        defaultValue: .string(MockKernelFixtures.aarch64KernelBoot.id),
        flag: "fixture"
    )

    public static let fields: [ConnectionField] = [fixture]

    /// The fixture `config` selects (AArch64 boot for unknown ids).
    public static func fixture(in config: TargetConnectionConfig) -> MockFixture {
        MockKernelFixtures.fixture(id: config.string(fixture))
    }
}
