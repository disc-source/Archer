import Foundation
import DebuggerCore

/// Display-ready data for one pointer-sized stack slot.
public struct StackSlotModel: Identifiable, Hashable, Sendable {
    /// Slot index from the stack pointer (0 = SP).
    public let id: Int
    /// "SP→" for the top slot, otherwise the hex byte offset, e.g. "+08".
    public let offsetLabel: String
    public let addressText: String
    public let valueText: String
    /// Non-nil when the slot's value looks like a followable address.
    public let followAddress: Address?

    public var isStackPointer: Bool { id == 0 }

    public init(id: Int, offsetLabel: String, addressText: String, valueText: String, followAddress: Address? = nil) {
        self.id = id
        self.offsetLabel = offsetLabel
        self.addressText = addressText
        self.valueText = valueText
        self.followAddress = followAddress
    }
}

/// Complete input for the SP-anchored dynamic stack view.
public struct StackViewPanelModel: Hashable, Sendable {
    /// e.g. "Dynamic Stack (RSP)".
    public let title: String
    /// Formatted stack pointer value for the header, when known.
    public let stackPointerText: String?
    /// nil when stack memory is unavailable.
    public let slots: [StackSlotModel]?

    public static let empty = StackViewPanelModel(title: "Dynamic Stack", stackPointerText: nil, slots: nil)

    public init(title: String, stackPointerText: String?, slots: [StackSlotModel]?) {
        self.title = title
        self.stackPointerText = stackPointerText
        self.slots = slots
    }

    public static func make(
        chunk: MemoryChunk?,
        stackPointer: Address?,
        architecture: TargetArchitecture
    ) -> StackViewPanelModel {
        let width = architecture.hexAddressWidth
        return StackViewPanelModel(
            title: "Dynamic Stack (\(architecture.stackPointerRegister.uppercased()))",
            stackPointerText: stackPointer?.formattedHex(width: width),
            slots: chunk.map { makeSlots(chunk: $0, wordSize: architecture.pointerWidthBytes, hexWidth: width) }
        )
    }

    private static func makeSlots(chunk: MemoryChunk, wordSize: Int, hexWidth: Int) -> [StackSlotModel] {
        guard wordSize > 0 else { return [] }
        let count = chunk.bytes.count / wordSize
        return (0..<count).map { idx in
            let offset = idx * wordSize
            let value = readWordLE(chunk.bytes, offset: offset, width: wordSize)
            return StackSlotModel(
                id: idx,
                offsetLabel: idx == 0 ? "SP→" : String(format: "+%02x", offset),
                addressText: chunk.address.adding(Int64(offset)).formattedHex(width: hexWidth),
                valueText: Address(value).formattedHex(width: hexWidth),
                followAddress: value >= RegistersPanelModel.minFollowableAddress ? Address(value) : nil
            )
        }
    }

    /// Reads a little-endian word of `width` bytes at `offset`; missing trailing bytes read as zero.
    static func readWordLE(_ data: Data, offset: Int, width: Int) -> UInt64 {
        var result: UInt64 = 0
        for i in 0..<width where offset + i < data.count {
            result |= UInt64(data[data.startIndex + offset + i]) << UInt64(i * 8)
        }
        return result
    }
}

/// User intents emitted by the stack view panel.
public enum StackViewPanelAction: Hashable, Sendable {
    case followInHex(Address)
}
