import AppKit
import DebuggerCore

// MARK: - Shared Column Layout Model

extension DisassemblyColumn {
    var minWidth: CGFloat {
        switch self {
        case .flow: return 48
        case .address: return 64
        case .opcodes: return 56
        case .mnemonic: return 52
        case .operands: return 90
        case .documentation: return 140
        case .comments: return 90
        }
    }

    var maxWidth: CGFloat {
        switch self {
        case .flow: return 240
        case .address: return 320
        case .opcodes: return 420
        case .mnemonic: return 260
        case .operands: return 900
        case .documentation: return 1100
        case .comments: return 900
        }
    }
}

struct ColumnFrame {
    let column: DisassemblyColumn
    let minX: CGFloat
    let width: CGFloat
    var maxX: CGFloat { minX + width }
}

final class DisassemblyColumnLayout {
    private var autoWidths: [DisassemblyColumn: CGFloat] = [
        .flow: 78,
        .address: 146,
        .opcodes: 130,
        .mnemonic: 88,
        .operands: 280,
        .documentation: 360,
        .comments: 240
    ]
    private var customWidths: [DisassemblyColumn: CGFloat] = [:]

    var activeResizeColumn: DisassemblyColumn?

    func visibleColumns(from selected: Set<DisassemblyColumn>) -> [DisassemblyColumn] {
        DisassemblyColumn.orderedVisible(from: selected)
    }

    func width(for column: DisassemblyColumn) -> CGFloat {
        customWidths[column] ?? autoWidths[column] ?? column.minWidth
    }

    func setCustomWidth(_ proposed: CGFloat, for column: DisassemblyColumn) {
        let clamped = min(column.maxWidth, max(column.minWidth, round(proposed)))
        customWidths[column] = clamped
    }

    func resetWidth(for column: DisassemblyColumn) {
        customWidths.removeValue(forKey: column)
    }

    func resetAllWidths() {
        customWidths.removeAll()
    }

    func updateAutoWidths(
        items: [DisassemblyItem],
        documentationByAddress: [Address: InstructionDocumentation],
        addressWidth: Int,
        monoFont: NSFont,
        boldMonoFont: NSFont,
        smallMonoFont: NSFont,
        docSummaryFont: NSFont
    ) {
        let addrSample = String(repeating: "0", count: max(addressWidth, 8)) as NSString
        autoWidths[.address] = ceil(addrSample.size(withAttributes: [.font: monoFont]).width) + 28

        var maxOpcodeW: CGFloat = 84
        var maxMnemonicW: CGFloat = 56
        var maxOperandsW: CGFloat = 200
        var maxDocW: CGFloat = 240
        let smallAttrs: [NSAttributedString.Key: Any] = [.font: smallMonoFont]
        let boldAttrs: [NSAttributedString.Key: Any] = [.font: boldMonoFont]
        let monoAttrs: [NSAttributedString.Key: Any] = [.font: monoFont]
        let summaryAttrs: [NSAttributedString.Key: Any] = [.font: docSummaryFont]
        let sepWidth = ("  —  " as NSString).size(withAttributes: summaryAttrs).width

        for item in items {
            if case .instruction(let ins) = item.kind {
                if !ins.opcodes.isEmpty {
                    let w = (ins.opcodes as NSString).size(withAttributes: smallAttrs).width
                    if w > maxOpcodeW { maxOpcodeW = w }
                }
                if !ins.mnemonic.isEmpty {
                    let w = (ins.mnemonic as NSString).size(withAttributes: boldAttrs).width
                    if w > maxMnemonicW { maxMnemonicW = w }
                }
                if !ins.operands.isEmpty {
                    let w = (ins.operands as NSString).size(withAttributes: monoAttrs).width
                    if w > maxOperandsW { maxOperandsW = w }
                }
                if let doc = documentationByAddress[ins.address] {
                    let synW = (doc.syntax as NSString).size(withAttributes: smallAttrs).width
                    let sumW = (doc.summary as NSString).size(withAttributes: summaryAttrs).width
                    let totalW = synW + sepWidth + sumW
                    if totalW > maxDocW { maxDocW = totalW }
                }
            }
        }

        autoWidths[.opcodes] = min(220, max(96, ceil(maxOpcodeW) + 20))
        autoWidths[.mnemonic] = min(124, max(76, ceil(maxMnemonicW) + 18))
        autoWidths[.operands] = min(380, max(220, ceil(maxOperandsW) + 24))
        autoWidths[.documentation] = min(520, max(260, ceil(maxDocW) + 22))
    }

    func columnFrames(visibleColumns selected: Set<DisassemblyColumn>) -> [ColumnFrame] {
        var x: CGFloat = 0
        var frames: [ColumnFrame] = []
        for col in visibleColumns(from: selected) {
            let w = width(for: col)
            frames.append(ColumnFrame(column: col, minX: x, width: w))
            x += w
        }
        return frames
    }

    func frame(for column: DisassemblyColumn, visibleColumns selected: Set<DisassemblyColumn>) -> ColumnFrame? {
        columnFrames(visibleColumns: selected).first { $0.column == column }
    }

    func totalWidth(visibleColumns selected: Set<DisassemblyColumn>) -> CGFloat {
        visibleColumns(from: selected).reduce(0) { $0 + width(for: $1) }
    }
}
