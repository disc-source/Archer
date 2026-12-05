import Foundation
import DebuggerCore

/// Display-ready data for one register row. Everything the view needs is precomputed.
public struct RegisterRowModel: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let displayValue: String
    public let rawHex: String
    public let annotation: String?
    public let group: RegisterGroup
    public let isChanged: Bool
    /// Non-nil when the value looks like a followable address.
    public let followAddress: Address?

    public init(
        name: String,
        displayValue: String,
        rawHex: String,
        annotation: String? = nil,
        group: RegisterGroup = .general,
        isChanged: Bool = false,
        followAddress: Address? = nil
    ) {
        self.id = name
        self.name = name
        self.displayValue = displayValue
        self.rawHex = rawHex
        self.annotation = annotation
        self.group = group
        self.isChanged = isChanged
        self.followAddress = followAddress
    }
}

/// Display-ready data for the clickable flag-bits bar.
public struct FlagBarModel: Hashable, Sendable {
    public let registerName: String
    /// AArch64 exception-level badge (e.g. "EL1h"); nil on other architectures.
    public let exceptionLevel: String?
    public let bits: [FlagBit]

    public init(registerName: String, exceptionLevel: String?, bits: [FlagBit]) {
        self.registerName = registerName
        self.exceptionLevel = exceptionLevel
        self.bits = bits
    }
}

/// Complete input for the registers panel view.
public struct RegistersPanelModel: Hashable, Sendable {
    public let rows: [RegisterRowModel]
    public let flagBar: FlagBarModel?

    /// Values below this are treated as plain integers, not addresses.
    public static let minFollowableAddress: UInt64 = 0x1000

    public static let empty = RegistersPanelModel(rows: [], flagBar: nil)

    public init(rows: [RegisterRowModel], flagBar: FlagBarModel?) {
        self.rows = rows
        self.flagBar = flagBar
    }

    public static func make(
        registers: [RegisterValue],
        changedNames: Set<String>,
        architecture: TargetArchitecture,
        filter: RegisterGroup?
    ) -> RegistersPanelModel {
        let pointerWidth = architecture.pointerWidthBytes
        let visible = filter.map { group in registers.filter { $0.group == group } } ?? registers

        let rows = visible.map { reg in
            RegisterRowModel(
                name: reg.name,
                displayValue: reg.formattedValue(pointerWidthBytes: pointerWidth),
                rawHex: reg.rawHex,
                annotation: reg.annotation,
                group: reg.group,
                isChanged: changedNames.contains(reg.name),
                followAddress: reg.numericValue
                    .flatMap { $0 >= minFollowableAddress ? Address($0) : nil }
            )
        }

        return RegistersPanelModel(rows: rows, flagBar: makeFlagBar(registers: registers, architecture: architecture))
    }

    private static func makeFlagBar(registers: [RegisterValue], architecture: TargetArchitecture) -> FlagBarModel? {
        guard let flagReg = registers.first(where: { $0.group == .flags }),
              let raw = flagReg.numericValue else { return nil }
        let bits = RegisterClassifier.decodeFlags(value: raw, architecture: architecture)
        guard !bits.isEmpty else { return nil }
        let el = architecture == .aarch64 ? RegisterClassifier.decodeAArch64ExceptionLevel(cpsr: raw) : nil
        return FlagBarModel(registerName: flagReg.name, exceptionLevel: el, bits: bits)
    }
}

/// User intents emitted by the registers panel.
public enum RegistersPanelAction: Hashable, Sendable {
    case select(name: String)
    case followInHex(Address)
    case toggleFlag(registerName: String, bit: FlagBit)
    case write(name: String, hexValue: String)
}
