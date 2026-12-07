import Foundation
import Observation
import DebuggerCore

/// The register snapshot for the selected frame, with change tracking and register writes.
@Observable
@MainActor
public final class RegistersStore {
    public internal(set) var values: [RegisterValue] = []
    /// Registers whose value changed in the last refresh.
    public internal(set) var changedNames: Set<String> = []

    @ObservationIgnored weak var session: (any DebugSession)?

    init() {}

    /// Numeric value of a register, matched case-insensitively.
    public func value(named name: String) -> UInt64? {
        Self.register(named: name, in: values)?.numericValue
    }

    public func write(name: String, hexValue: String) {
        guard let session else { return }
        session.runBackendAction { backend in
            try await backend.writeRegister(name: name, hexValue: hexValue)
            await session.refreshAll(forceFull: false)
        }
    }

    /// Flips one flag bit and writes the register back.
    public func toggleFlag(registerName: String, bit: FlagBit) {
        guard let reg = Self.register(named: registerName, in: values),
              let current = reg.numericValue else { return }
        write(name: reg.name, hexValue: Address(Self.togglingBit(bit, in: current)).shortHex)
    }

    /// Fetches registers and records which changed. Leaves state untouched if cancelled.
    func reload(using backend: any DebuggerBackend, threadID: String?, frameIndex: Int) async throws {
        let fresh = try await backend.fetchRegisters(threadID: threadID, frameIndex: frameIndex)
        guard !Task.isCancelled else { return }
        changedNames = DiffEngine.changedRegisters(previous: values, current: fresh)
        values = fresh
    }

    func reset() {
        values = []
        changedNames = []
    }

    // MARK: - Pure helpers

    static func register(named name: String, in values: [RegisterValue]) -> RegisterValue? {
        let lowered = name.lowercased()
        return values.first { $0.name.lowercased() == lowered }
    }

    static func togglingBit(_ bit: FlagBit, in value: UInt64) -> UInt64 {
        value ^ (1 << UInt64(bit.bitIndex))
    }

    /// The register's value as 8 little-endian bytes for the value inspector; nil if non-numeric.
    nonisolated static func inspectorBytes(for register: RegisterValue) -> Data? {
        guard let value = register.numericValue else { return nil }
        var le = value.littleEndian
        return Data(bytes: &le, count: 8)
    }
}
