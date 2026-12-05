import Foundation
import DebuggerCore

/// The selected value decoded into the footer's numeric views.
public struct ValueReadout: Hashable, Sendable {
    public let label: String
    /// "hex: 0x…"
    public let hexText: String
    /// "u64: …"
    public let unsignedText: String
    /// "i64: …"
    public let signedText: String
    /// "bin: …" (low 16 bits)
    public let binaryText: String

    public init(label: String, hexText: String, unsignedText: String, signedText: String, binaryText: String) {
        self.label = label
        self.hexText = hexText
        self.unsignedText = unsignedText
        self.signedText = signedText
        self.binaryText = binaryText
    }

    public init(label: String, value: UInt64) {
        self.init(
            label: label,
            hexText: "hex: \(Address(value).shortHex)",
            unsignedText: "u64: \(value)",
            signedText: "i64: \(Int64(bitPattern: value))",
            binaryText: "bin: \(String(value & 0xFFFF, radix: 2))"
        )
    }
}

/// What the left side of the footer shows.
public enum ValueInspectorStatus: Hashable, Sendable {
    /// A value is selected for inspection.
    case value(ValueReadout)
    /// Nothing selected: show the current program counter, e.g. "PC: 0x…".
    case programCounter(String)
    /// Nothing selected and no PC known.
    case idle

    public static let idleText = "Ready — Press ⌘K for Command Palette"
}

/// Complete input for the value inspector footer bar.
public struct ValueInspectorFooterModel: Hashable, Sendable {
    public let status: ValueInspectorStatus
    /// "Highlight: <token> ✕" when a token is highlighted.
    public let highlightText: String?
    public let architectureName: String

    public init(status: ValueInspectorStatus, highlightText: String?, architectureName: String) {
        self.status = status
        self.highlightText = highlightText
        self.architectureName = architectureName
    }

    public static func make(
        selectedBytes: Data,
        selectedLabel: String,
        activePC: Address?,
        highlightedToken: String?,
        architecture: TargetArchitecture
    ) -> ValueInspectorFooterModel {
        let status: ValueInspectorStatus
        if !selectedBytes.isEmpty {
            status = .value(ValueReadout(label: selectedLabel, value: readUInt64LE(selectedBytes)))
        } else if let pc = activePC {
            status = .programCounter("PC: \(pc.formattedHex(width: architecture.hexAddressWidth))")
        } else {
            status = .idle
        }
        return ValueInspectorFooterModel(
            status: status,
            highlightText: highlightedToken.map { "Highlight: \($0) ✕" },
            architectureName: architecture.displayName
        )
    }

    /// Little-endian read of up to the first 8 bytes; shorter input is zero-extended.
    static func readUInt64LE(_ data: Data) -> UInt64 {
        var v: UInt64 = 0
        for (i, b) in data.prefix(8).enumerated() {
            v |= UInt64(b) << UInt64(i * 8)
        }
        return v
    }
}

/// User intents emitted by the value inspector footer.
public enum ValueInspectorFooterAction: Hashable, Sendable {
    case clearHighlight
}
