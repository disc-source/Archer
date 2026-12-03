import SwiftUI
import AppKit
import DebuggerCore

/// AppKit-backed OllyDbg/x64dbg-style Disassembly canvas with Bezier jump arrows, taken/not-taken badges, and token highlighting.
public struct DisassemblyCanvasView: NSViewRepresentable {
    public let items: [DisassemblyItem]
    public let branchArrows: [BranchArrow]
    public let activePC: Address?
    public let selectedAddress: Address?
    public let highlightedSourceLine: Int?
    public let highlightedToken: String?
    public let breakpointAddresses: Set<Address>
    public let showOpcodes: Bool
    public let addressWidth: Int

    public let onSelectInstruction: (DisassemblyInstruction) -> Void
    public let onToggleBreakpoint: (Address) -> Void
    public let onHighlightToken: (String?) -> Void
    public let onFollowAddress: (Address) -> Void

    public init(
        items: [DisassemblyItem],
        branchArrows: [BranchArrow],
        activePC: Address?,
        selectedAddress: Address?,
        highlightedSourceLine: Int?,
        highlightedToken: String?,
        breakpointAddresses: Set<Address>,
        showOpcodes: Bool,
        addressWidth: Int = 16,
        onSelectInstruction: @escaping (DisassemblyInstruction) -> Void,
        onToggleBreakpoint: @escaping (Address) -> Void,
        onHighlightToken: @escaping (String?) -> Void,
        onFollowAddress: @escaping (Address) -> Void
    ) {
        self.items = items
        self.branchArrows = branchArrows
        self.activePC = activePC
        self.selectedAddress = selectedAddress
        self.highlightedSourceLine = highlightedSourceLine
        self.highlightedToken = highlightedToken
        self.breakpointAddresses = breakpointAddresses
        self.showOpcodes = showOpcodes
        self.addressWidth = addressWidth
        self.onSelectInstruction = onSelectInstruction
        self.onToggleBreakpoint = onToggleBreakpoint
        self.onHighlightToken = onHighlightToken
        self.onFollowAddress = onFollowAddress
    }

    public func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = NSColor(calibratedRed: 0.09, green: 0.10, blue: 0.12, alpha: 1.0)

        let canvas = DisassemblyNSView()
        scrollView.documentView = canvas
        return scrollView
    }

    public func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let canvas = scrollView.documentView as? DisassemblyNSView else { return }
        let pcChanged = canvas.activePC != activePC

        canvas.items = items
        canvas.branchArrows = branchArrows
        canvas.activePC = activePC
        canvas.selectedAddress = selectedAddress
        canvas.highlightedSourceLine = highlightedSourceLine
        canvas.highlightedToken = highlightedToken
        canvas.breakpointAddresses = breakpointAddresses
        canvas.showOpcodes = showOpcodes
        canvas.addressWidth = addressWidth
        canvas.onSelectInstruction = onSelectInstruction
        canvas.onToggleBreakpoint = onToggleBreakpoint
        canvas.onHighlightToken = onHighlightToken
        canvas.onFollowAddress = onFollowAddress

        let minWidth = max(scrollView.contentSize.width, 1160)
        let height = max(scrollView.contentSize.height, CGFloat(max(items.count, 1)) * canvas.rowHeight + 24)
        canvas.frame = NSRect(x: 0, y: 0, width: minWidth, height: height)
        canvas.needsDisplay = true

        if pcChanged, let pc = activePC,
           let row = items.firstIndex(where: {
               if case .instruction(let ins) = $0.kind { return ins.address == pc }
               return false
           }) {
            let targetY = CGFloat(row) * canvas.rowHeight
            let visible = scrollView.documentVisibleRect
            if targetY < visible.minY + 40 || targetY > visible.maxY - 60 {
                canvas.scrollToVisible(NSRect(x: 0, y: max(0, targetY - 100), width: 10, height: 220))
            }
        }
    }
}

final class DisassemblyNSView: NSView {
    let rowHeight: CGFloat = 20.0
    let bpGutterWidth: CGFloat = 22.0
    let arrowGutterWidth: CGFloat = 56.0

    var items: [DisassemblyItem] = []
    var branchArrows: [BranchArrow] = []
    var activePC: Address?
    var selectedAddress: Address?
    var highlightedSourceLine: Int?
    var highlightedToken: String?
    var breakpointAddresses: Set<Address> = []
    var showOpcodes: Bool = true
    var addressWidth: Int = 16

    var onSelectInstruction: ((DisassemblyInstruction) -> Void)?
    var onToggleBreakpoint: ((Address) -> Void)?
    var onHighlightToken: ((String?) -> Void)?
    var onFollowAddress: ((Address) -> Void)?

    private let monoFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    private let boldMonoFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold)
    private let smallMonoFont = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)

    override var isFlipped: Bool { true }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        let row = Int(pt.y / rowHeight)
        guard row >= 0, row < items.count else { return }

        guard case .instruction(let ins) = items[row].kind else { return }

        if pt.x < bpGutterWidth {
            onToggleBreakpoint?(ins.address)
            return
        }

        onSelectInstruction?(ins)

        // Double-click or Cmd-click follows a branch target address
        if event.clickCount == 2 || event.modifierFlags.contains(.command) {
            if let arrow = branchArrows.first(where: { $0.sourceAddress == ins.address }) {
                onFollowAddress?(arrow.targetAddress)
                return
            }
        }

        // Token highlight heuristic: clicking in operands highlights the first register token
        let operandsStartX = bpGutterWidth + arrowGutterWidth + 8 + addressColumnWidth + (showOpcodes ? opcodeColumnWidth : 0) + mnemonicColumnWidth
        if pt.x >= operandsStartX {
            let regToken = ins.operandTokens.first { tok in
                let clean = tok.lowercased()
                return clean.count >= 2 && clean.count <= 5 && !clean.hasPrefix("0x") && clean.first?.isLetter == true
            }
            if let regToken {
                onHighlightToken?(highlightedToken == regToken ? nil : regToken)
            }
        }
    }

    private var truncatingStyle: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        return style
    }()

    private var addressColumnWidth: CGFloat {
        let sample = String(repeating: "0", count: addressWidth) as NSString
        return ceil(sample.size(withAttributes: [.font: monoFont]).width) + 22
    }

    private var opcodeColumnWidth: CGFloat {
        var maxW: CGFloat = 84
        let attrs: [NSAttributedString.Key: Any] = [.font: smallMonoFont]
        for item in items {
            if case .instruction(let ins) = item.kind, !ins.opcodes.isEmpty {
                let w = (ins.opcodes as NSString).size(withAttributes: attrs).width
                if w > maxW { maxW = w }
            }
        }
        return min(220, max(96, ceil(maxW) + 18))
    }

    private var mnemonicColumnWidth: CGFloat {
        var maxW: CGFloat = 56
        let attrs: [NSAttributedString.Key: Any] = [.font: boldMonoFont]
        for item in items {
            if case .instruction(let ins) = item.kind, !ins.mnemonic.isEmpty {
                let w = (ins.mnemonic as NSString).size(withAttributes: attrs).width
                if w > maxW { maxW = w }
            }
        }
        return min(124, max(76, ceil(maxW) + 16))
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(calibratedRed: 0.09, green: 0.10, blue: 0.12, alpha: 1.0).setFill()
        dirtyRect.fill()

        let gutterTotal = bpGutterWidth + arrowGutterWidth
        NSColor(calibratedRed: 0.11, green: 0.12, blue: 0.14, alpha: 1.0).setFill()
        NSRect(x: 0, y: dirtyRect.minY, width: gutterTotal, height: dirtyRect.height).fill()

        NSColor(white: 1.0, alpha: 0.08).setStroke()
        let divider = NSBezierPath()
        divider.move(to: NSPoint(x: gutterTotal, y: dirtyRect.minY))
        divider.line(to: NSPoint(x: gutterTotal, y: dirtyRect.maxY))
        divider.stroke()

        guard !items.isEmpty else { return }
        let startRow = max(0, Int(floor(dirtyRect.minY / rowHeight)))
        let endRow = min(items.count - 1, Int(ceil(dirtyRect.maxY / rowHeight)))

        let addrColW = addressColumnWidth
        let opcodeColW = showOpcodes ? opcodeColumnWidth : 0
        let mnColW = mnemonicColumnWidth

        // 1. Draw rows (background, breakpoint, address, opcodes, mnemonic, operands, comments)
        if startRow <= endRow {
        for row in startRow...endRow {
            let y = CGFloat(row) * rowHeight
            let rowRect = NSRect(x: gutterTotal, y: y, width: bounds.width - gutterTotal, height: rowHeight)

            switch items[row].kind {
            case .sourceHeader(let file, let line, let text):
                NSColor(calibratedRed: 0.15, green: 0.17, blue: 0.21, alpha: 0.9).setFill()
                rowRect.fill()
                let label = "  \((file as NSString).lastPathComponent):\(line)  \(text?.trimmingCharacters(in: .whitespaces) ?? "")"
                (label as NSString).draw(at: NSPoint(x: gutterTotal + 4, y: y + 3), withAttributes: [
                    .font: smallMonoFont,
                    .foregroundColor: NSColor(calibratedRed: 0.65, green: 0.82, blue: 0.96, alpha: 0.9)
                ])

            case .instruction(let ins):
                let isPC = (ins.address == activePC)
                let isSelected = (ins.address == selectedAddress)
                let matchesSource = (highlightedSourceLine != nil && ins.sourceLine == highlightedSourceLine)

                if isPC {
                    NSColor(calibratedRed: 0.16, green: 0.34, blue: 0.56, alpha: 0.52).setFill()
                    rowRect.fill()
                } else if isSelected {
                    NSColor(calibratedRed: 0.24, green: 0.28, blue: 0.36, alpha: 0.55).setFill()
                    rowRect.fill()
                } else if matchesSource {
                    NSColor(calibratedRed: 0.90, green: 0.72, blue: 0.25, alpha: 0.12).setFill()
                    rowRect.fill()
                }

                // Breakpoint dot
                if breakpointAddresses.contains(ins.address) {
                    NSColor.systemRed.setFill()
                    NSBezierPath(ovalIn: NSRect(x: 6, y: y + 5, width: 10, height: 10)).fill()
                }

                var x = gutterTotal + 8

                // Active PC chevron
                if isPC {
                    let chevron = NSBezierPath()
                    chevron.move(to: NSPoint(x: x - 5, y: y + 5))
                    chevron.line(to: NSPoint(x: x + 2, y: y + rowHeight / 2))
                    chevron.line(to: NSPoint(x: x - 5, y: y + rowHeight - 5))
                    chevron.close()
                    NSColor.systemYellow.setFill()
                    chevron.fill()
                }

                // Address
                let addrText = ins.address.formattedHex(width: addressWidth, prefix: false) as NSString
                addrText.draw(at: NSPoint(x: x + 6, y: y + 2), withAttributes: [
                    .font: monoFont,
                    .foregroundColor: isPC ? NSColor.systemYellow : NSColor(white: 0.56, alpha: 1.0)
                ])
                x += addrColW

                // Opcodes (bounded rect with tail truncation so long x86-64 opcodes never overlap mnemonics)
                if showOpcodes {
                    let opcodeRect = NSRect(x: x, y: y + 2, width: opcodeColW - 12, height: rowHeight - 2)
                    (ins.opcodes as NSString).draw(
                        with: opcodeRect,
                        options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                        attributes: [
                            .font: smallMonoFont,
                            .foregroundColor: NSColor(white: 0.42, alpha: 1.0),
                            .paragraphStyle: truncatingStyle
                        ]
                    )
                    x += opcodeColW
                }

                // Mnemonic (bounded rect with semantic coloring)
                let mnColor = mnemonicColor(ins.mnemonic)
                let mnRect = NSRect(x: x, y: y + 2, width: mnColW - 8, height: rowHeight - 2)
                (ins.mnemonic as NSString).draw(
                    with: mnRect,
                    options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                    attributes: [
                        .font: boldMonoFont,
                        .foregroundColor: mnColor,
                        .paragraphStyle: truncatingStyle
                    ]
                )
                x += mnColW

                // Operands with interactive token highlighting
                let opX = drawOperands(ins.operandTokens, at: NSPoint(x: x, y: y + 2))

                // Taken / Not-Taken badge for active PC conditional branch
                var badgeOffset = opX + 10
                if let arrow = branchArrows.first(where: { $0.sourceAddress == ins.address && $0.evaluation != .unknown }) {
                    let isTaken = arrow.evaluation == .taken
                    let badge = isTaken ? "✓ TAKEN" : "✗ NOT TAKEN"
                    let bg = isTaken ? NSColor.systemGreen.withAlphaComponent(0.22) : NSColor.systemGray.withAlphaComponent(0.22)
                    let fg = isTaken ? NSColor.systemGreen : NSColor(white: 0.65, alpha: 1.0)
                    let size = (badge as NSString).size(withAttributes: [.font: smallMonoFont])
                    let pill = NSRect(x: badgeOffset, y: y + 2, width: size.width + 10, height: rowHeight - 4)
                    bg.setFill()
                    NSBezierPath(roundedRect: pill, xRadius: 4, yRadius: 4).fill()
                    (badge as NSString).draw(at: NSPoint(x: pill.minX + 5, y: y + 3), withAttributes: [
                        .font: smallMonoFont,
                        .foregroundColor: fg
                    ])
                    badgeOffset += pill.width + 10
                }

                // Inline comment
                if let comment = ins.comment, !comment.isEmpty {
                    ("; " + comment as NSString).draw(at: NSPoint(x: badgeOffset, y: y + 2), withAttributes: [
                        .font: smallMonoFont,
                        .foregroundColor: NSColor(calibratedRed: 0.48, green: 0.68, blue: 0.56, alpha: 0.9)
                    ])
                }
            }
        }
        }

        // 2. Draw OllyDbg/x64dbg Jump Arrows in the arrow gutter
        drawJumpArrows(in: dirtyRect)
    }

    private func drawJumpArrows(in dirtyRect: NSRect) {
        let rightEdge = bpGutterWidth + arrowGutterWidth - 5
        let laneSpacing: CGFloat = 9.0

        for arrow in branchArrows {
            let isActive = (arrow.sourceAddress == activePC || arrow.sourceAddress == selectedAddress)
            let y1 = CGFloat(arrow.sourceRow) * rowHeight + rowHeight * 0.5
            let targetRow = arrow.targetRow ?? (arrow.isBackward ? 0 : max(0, items.count - 1))
            let y2 = CGFloat(targetRow) * rowHeight + rowHeight * 0.5

            let minY = min(y1, y2)
            let maxY = max(y1, y2)
            if maxY < dirtyRect.minY - 20 || minY > dirtyRect.maxY + 20 { continue }

            let laneX = max(bpGutterWidth + 5, rightEdge - CGFloat(arrow.lane + 1) * laneSpacing)
            let path = NSBezierPath()
            path.lineWidth = isActive ? 2.0 : 1.15
            path.lineJoinStyle = .round

            path.move(to: NSPoint(x: rightEdge, y: y1))
            path.line(to: NSPoint(x: laneX, y: y1))
            path.line(to: NSPoint(x: laneX, y: y2))
            path.line(to: NSPoint(x: rightEdge - 2, y: y2))

            if !isActive && arrow.kind == .conditional {
                let pattern: [CGFloat] = [3, 2]
                path.setLineDash(pattern, count: 2, phase: 0)
            }

            let color: NSColor
            if isActive {
                color = arrow.evaluation == .notTaken ? NSColor.systemGray : (arrow.isBackward ? NSColor.systemOrange : NSColor.systemGreen)
            } else {
                color = arrow.isBackward
                    ? NSColor(calibratedRed: 0.92, green: 0.55, blue: 0.25, alpha: 0.55)
                    : NSColor(calibratedRed: 0.45, green: 0.72, blue: 0.96, alpha: 0.50)
            }

            color.setStroke()
            path.stroke()

            // Arrowhead at target row
            if arrow.targetRow != nil {
                let head = NSBezierPath()
                head.move(to: NSPoint(x: rightEdge, y: y2))
                head.line(to: NSPoint(x: rightEdge - 5, y: y2 - 3.2))
                head.line(to: NSPoint(x: rightEdge - 5, y: y2 + 3.2))
                head.close()
                color.setFill()
                head.fill()
            }
        }
    }

    private func drawOperands(_ tokens: [String], at origin: NSPoint) -> CGFloat {
        var x = origin.x
        let hlLower = highlightedToken?.lowercased()
        for token in tokens {
            let lower = token.lowercased()
            let color: NSColor
            if lower.hasPrefix("0x") || lower.hasPrefix("#") || lower.hasPrefix("$") {
                color = NSColor(calibratedRed: 0.62, green: 0.85, blue: 0.60, alpha: 1.0)
            } else if token.count == 1 && !token.first!.isLetter && !token.first!.isNumber {
                color = NSColor(white: 0.60, alpha: 1.0)
            } else {
                color = NSColor(calibratedRed: 0.76, green: 0.84, blue: 0.98, alpha: 1.0)
            }

            let attrs: [NSAttributedString.Key: Any] = [.font: monoFont, .foregroundColor: color]
            let size = (token as NSString).size(withAttributes: attrs)

            if let hlLower, lower == hlLower {
                NSColor.systemYellow.withAlphaComponent(0.28).setFill()
                NSBezierPath(roundedRect: NSRect(x: x - 1, y: origin.y, width: size.width + 2, height: rowHeight - 4), xRadius: 3, yRadius: 3).fill()
            }

            (token as NSString).draw(at: NSPoint(x: x, y: origin.y), withAttributes: attrs)
            x += size.width
        }
        return x
    }

    private func mnemonicColor(_ mnemonic: String) -> NSColor {
        let m = mnemonic.lowercased()
        if m == "ret" || m == "eret" || m == "iretq" {
            return NSColor(calibratedRed: 0.96, green: 0.45, blue: 0.48, alpha: 1.0)
        }
        if m == "call" || m == "bl" || m == "blr" {
            return NSColor(calibratedRed: 0.40, green: 0.84, blue: 0.96, alpha: 1.0)
        }
        if m.hasPrefix("j") || m == "b" || m.hasPrefix("b.") || m.hasPrefix("cb") || m.hasPrefix("tb") {
            return NSColor(calibratedRed: 0.98, green: 0.70, blue: 0.32, alpha: 1.0)
        }
        if m.hasPrefix("cmp") || m.hasPrefix("tst") || m.hasPrefix("test") {
            return NSColor(calibratedRed: 0.84, green: 0.60, blue: 0.98, alpha: 1.0)
        }
        if m == "dsb" || m == "isb" || m == "tlbi" || m == "msr" || m == "mrs" {
            return NSColor(calibratedRed: 0.98, green: 0.50, blue: 0.78, alpha: 1.0)
        }
        return NSColor(calibratedRed: 0.56, green: 0.78, blue: 0.98, alpha: 1.0)
    }
}
