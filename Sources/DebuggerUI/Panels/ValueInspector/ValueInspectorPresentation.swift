import Foundation
import DebuggerCore

/// What the value inspector is showing: a register by name, or memory at an address.
public enum InspectedValue: Hashable, Sendable {
    case register(String)
    case memory(Address, MemorySpace)

    /// "rax" or "0x…".
    public var label: String {
        switch self {
        case .register(let name): return name
        case .memory(let address, _): return address.shortHex
        }
    }
}

/// How many bytes of the inspected value to decode.
public enum ValueWidth: Int, CaseIterable, Hashable, Sendable {
    case bits8 = 1, bits16 = 2, bits32 = 4, bits64 = 8

    public var byteCount: Int { rawValue }
    public var bitCount: Int { rawValue * 8 }
    /// "32-bit"
    public var title: String { "\(bitCount)-bit" }
}

/// Which sources of inspected values are re-read on every stop, because their panels are on screen.
public struct ValueInspectorSources: Hashable, Sendable {
    public var registers: Bool
    public var hex: Bool
    public var stack: Bool

    public init(registers: Bool, hex: Bool, stack: Bool) {
        self.registers = registers
        self.hex = hex
        self.stack = stack
    }

    public static let all = ValueInspectorSources(registers: true, hex: true, stack: true)
}

/// The inspected value decoded at one width.
public struct ValueReadout: Hashable, Sendable {
    public let label: String
    public let width: ValueWidth
    /// Widths the available bytes allow; the footer's width menu enables only these.
    public let availableWidths: [ValueWidth]
    /// "hex: 0x…", zero-padded to the width.
    public let hexText: String
    /// "u32: …"
    public let unsignedText: String
    /// "i32: …"
    public let signedText: String
    /// "f32: …" / "f64: …"; nil for 8- and 16-bit.
    public let floatText: String?
    /// "bin: …", every bit of the width, grouped by byte (most significant first).
    public let binaryText: String
    /// The value could not be re-read (its panel is hidden, or it is no longer loaded), so this
    /// is what it was when selected.
    public let isStale: Bool

    public init(label: String, bytes: Data, width: ValueWidth, availableWidths: [ValueWidth], isStale: Bool) {
        let value = ValueInspectorFooterModel.readUInt64LE(bytes.prefix(width.byteCount))
        let bits = width.bitCount
        let signed: Int64 = bits == 64
            ? Int64(bitPattern: value)
            : Int64(bitPattern: value << UInt64(64 - bits)) >> Int64(64 - bits)
        self.label = label
        self.width = width
        self.availableWidths = availableWidths
        self.hexText = "hex: 0x" + Self.padded(String(value, radix: 16), to: width.byteCount * 2)
        self.unsignedText = "u\(bits): \(value)"
        self.signedText = "i\(bits): \(signed)"
        switch width {
        case .bits32: self.floatText = "f32: " + Self.floatText(Float(bitPattern: UInt32(truncatingIfNeeded: value)))
        case .bits64: self.floatText = "f64: " + Self.floatText(Double(bitPattern: value))
        case .bits8, .bits16: self.floatText = nil
        }
        let binary = Self.padded(String(value, radix: 2), to: bits)
        self.binaryText = "bin: " + stride(from: 0, to: bits, by: 8).map { start in
            let lower = binary.index(binary.startIndex, offsetBy: start)
            return String(binary[lower..<binary.index(lower, offsetBy: 8)])
        }.joined(separator: " ")
        self.isStale = isStale
    }

    /// Shortest round-tripping decimal; any NaN is plain "nan" (Swift prints its sign and payload).
    private static func floatText<F: BinaryFloatingPoint & LosslessStringConvertible>(_ value: F) -> String {
        value.isNaN ? "nan" : value.description
    }

    private static func padded(_ digits: String, to count: Int) -> String {
        String(repeating: "0", count: max(0, count - digits.count)) + digits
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

    public static let idleText = "Ready"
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

    /// - Parameters:
    ///   - snapshot: the bytes when `inspected` was selected, used when it can't be re-read.
    ///   - width: the width the user picked; nil uses the architecture's pointer width.
    ///   - sources: which of registers, hex and stack memory are current.
    public static func make(
        inspected: InspectedValue?,
        snapshot: Data,
        width: ValueWidth?,
        registers: [RegisterValue],
        hexChunk: MemoryChunk?,
        stackChunk: MemoryChunk?,
        sources: ValueInspectorSources,
        activePC: Address?,
        highlightedToken: String?,
        architecture: TargetArchitecture
    ) -> ValueInspectorFooterModel {
        let status: ValueInspectorStatus
        if let inspected, let readout = readout(
            of: inspected, snapshot: snapshot, width: width, registers: registers,
            hexChunk: hexChunk, stackChunk: stackChunk, sources: sources, architecture: architecture
        ) {
            status = .value(readout)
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

    static func readout(
        of inspected: InspectedValue, snapshot: Data, width: ValueWidth?, registers: [RegisterValue],
        hexChunk: MemoryChunk?, stackChunk: MemoryChunk?, sources: ValueInspectorSources,
        architecture: TargetArchitecture
    ) -> ValueReadout? {
        let live = liveBytes(of: inspected, registers: registers, hexChunk: hexChunk, stackChunk: stackChunk, sources: sources)
        let bytes = live ?? snapshot
        let available = ValueWidth.allCases.filter { $0.byteCount <= bytes.count }
        guard let widest = available.last else { return nil }
        let preferred = width ?? ValueWidth(rawValue: architecture.pointerWidthBytes) ?? .bits64
        let chosen = available.contains(preferred) ? preferred : widest
        return ValueReadout(label: inspected.label, bytes: bytes, width: chosen, availableWidths: available, isStale: live == nil)
    }

    /// The value's bytes in the current registers or memory, or nil when its source isn't kept
    /// current or no longer holds it. Memory stops at the first unreadable byte.
    static func liveBytes(
        of inspected: InspectedValue, registers: [RegisterValue],
        hexChunk: MemoryChunk?, stackChunk: MemoryChunk?, sources: ValueInspectorSources
    ) -> Data? {
        switch inspected {
        case .register(let name):
            guard sources.registers, let reg = registers.first(where: { $0.name == name }) else { return nil }
            return RegistersStore.inspectorBytes(for: reg)
        case .memory(let address, let space):
            let chunks = [sources.hex ? hexChunk : nil, sources.stack ? stackChunk : nil].compactMap { $0 }
            for chunk in chunks where chunk.space == space && address >= chunk.address {
                let offset = address.rawValue - chunk.address.rawValue
                guard offset < UInt64(chunk.bytes.count) else { continue }
                let start = Int(offset)
                var end = min(start + ValueWidth.bits64.byteCount, chunk.bytes.count)
                if let unreadable = (start..<end).first(where: chunk.unreadableOffsets.contains) { end = unreadable }
                guard end > start else { continue }
                let base = chunk.bytes.startIndex
                return Data(chunk.bytes[(base + start)..<(base + end)])
            }
            return nil
        }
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
    /// Stop inspecting the value, so the footer shows the PC again.
    case clearValue
    /// nil goes back to the architecture's pointer width.
    case setWidth(ValueWidth?)
}
