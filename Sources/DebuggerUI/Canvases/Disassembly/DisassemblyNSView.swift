import SwiftUI
import DebuggerCore

// MARK: - Virtualized Disassembly Canvas

/// Draws a `DisassemblyViewModel` and reports user intent as `DisassemblyAction`s.
/// All text, styles, tooltips and menus come precomputed; the only state kept here is
/// pointer hover, which never leaves the view.
final class DisassemblyNSView: NSView {
    let rowHeight: CGFloat = 20.0
    let bpGutterWidth: CGFloat = 22.0
    let columnLayout: DisassemblyColumnLayout

    /// Everything the canvas renders; set by `DisassemblyContainerView`.
    var model = DisassemblyViewModel.empty
    var onAction: ((DisassemblyAction) -> Void)?

    var rows: [DisassemblyRowViewModel] { model.rows }
    var visibleColumns: Set<DisassemblyColumn> { model.visibleColumns }

    let monoFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    let boldMonoFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold)
    let smallMonoFont = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
    let docSummaryFont = NSFont.systemFont(ofSize: 11.5, weight: .regular)

    private var hoverTrackingArea: NSTrackingArea?
    private var lastTooltipKey: String?
    private var hoveredRow: Int?
    private var hoveredBPGutterRow: Int?
    /// Entries of the open context menu; menu items point into it by tag.
    private var contextMenuEntries: [DisassemblyMenuEntry] = []

    override var isFlipped: Bool { true }

    init(columnLayout: DisassemblyColumnLayout) {
        self.columnLayout = columnLayout
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// 0-based row under a vertical position, or nil when outside the listing.
    static func row(atY y: CGFloat, rowHeight: CGFloat, rowCount: Int) -> Int? {
        let row = Int(y / rowHeight)
        return (row >= 0 && row < rowCount) ? row : nil
    }

    private func instructionRow(atY y: CGFloat) -> (index: Int, row: DisassemblyInstructionRowViewModel)? {
        guard let index = Self.row(atY: y, rowHeight: rowHeight, rowCount: rows.count),
              let row = rows[index].instruction
        else { return nil }
        return (index, row)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = hoverTrackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    // MARK: - Pointer

    override func mouseMoved(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        let frames = columnLayout.columnFrames(visibleColumns: visibleColumns)
        let flowFrame = frames.first { $0.column == .flow }

        let validRow = Self.row(atY: pt.y, rowHeight: rowHeight, rowCount: rows.count)
        let newBPRow: Int? = {
            guard let r = validRow, let ff = flowFrame,
                  pt.x >= ff.minX && pt.x < ff.minX + bpGutterWidth
            else { return nil }
            return r
        }()

        if hoveredRow != validRow || hoveredBPGutterRow != newBPRow {
            hoveredRow = validRow
            hoveredBPGutterRow = newBPRow
            needsDisplay = true
        }

        guard let index = validRow, let row = rows[index].instruction else {
            clearTooltipIfNeeded()
            return
        }

        // 1. Live register value when hovering a register token in the Operands column
        if let operandsFrame = frames.first(where: { $0.column == .operands }),
           pt.x >= operandsFrame.minX && pt.x < operandsFrame.maxX,
           let token = operandToken(in: row.operands, atX: pt.x, originX: operandsFrame.minX + 8),
           let tooltip = token.tooltip {
            setTooltip(tooltip, key: "reg:\(index):\(token.text.lowercased()):\(tooltip)")
            return
        }

        // 2. Instruction documentation when hovering the Mnemonic or Documentation column
        let inDoc = frames.first { $0.column == .documentation }.map { pt.x >= $0.minX && pt.x < $0.maxX } ?? false
        let inMnemonic = frames.first { $0.column == .mnemonic }.map { pt.x >= $0.minX && pt.x < $0.maxX } ?? false
        guard inDoc || inMnemonic, let tooltip = row.mnemonicTooltip else {
            clearTooltipIfNeeded()
            return
        }
        setTooltip(tooltip, key: "\(row.address.rawValue):\(row.mnemonic)")
    }

    private func setTooltip(_ text: String, key: String) {
        guard key != lastTooltipKey else { return }
        lastTooltipKey = key
        toolTip = text
    }

    override func mouseExited(with event: NSEvent) {
        if hoveredRow != nil || hoveredBPGutterRow != nil {
            hoveredRow = nil
            hoveredBPGutterRow = nil
            needsDisplay = true
        }
        clearTooltipIfNeeded()
    }

    private func clearTooltipIfNeeded() {
        if lastTooltipKey != nil || toolTip != nil {
            lastTooltipKey = nil
            toolTip = nil
        }
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        guard let (_, row) = instructionRow(atY: pt.y) else { return }

        if let flowFrame = columnLayout.frame(for: .flow, visibleColumns: visibleColumns),
           pt.x >= flowFrame.minX && pt.x < flowFrame.minX + bpGutterWidth {
            onAction?(row.breakpointAction)
            return
        }

        onAction?(row.selectAction)

        // Double-click or ⌘-click follows a branch/call target
        if event.clickCount == 2 || event.modifierFlags.contains(.command), let follow = row.followAction {
            onAction?(follow)
            return
        }

        // Token click in the Operands column
        if let operandsFrame = columnLayout.frame(for: .operands, visibleColumns: visibleColumns),
           pt.x >= operandsFrame.minX && pt.x < operandsFrame.maxX,
           let action = operandToken(in: row.operands, atX: pt.x, originX: operandsFrame.minX + 8)?.clickAction {
            onAction?(action)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let pt = convert(event.locationInWindow, from: nil)
        guard let (_, row) = instructionRow(atY: pt.y) else { return nil }

        onAction?(row.selectAction)
        contextMenuEntries = row.menu

        let menu = NSMenu(title: "Disassembly")
        for (index, entry) in row.menu.enumerated() {
            switch entry {
            case .separator:
                menu.addItem(.separator())
            case .item(let title, _):
                let item = NSMenuItem(title: title, action: #selector(contextMenuItemChosen(_:)), keyEquivalent: "")
                item.target = self
                item.tag = index
                menu.addItem(item)
            }
        }
        return menu
    }

    @objc private func contextMenuItemChosen(_ sender: NSMenuItem) {
        guard contextMenuEntries.indices.contains(sender.tag),
              case .item(_, let action) = contextMenuEntries[sender.tag]
        else { return }
        onAction?(action)
    }

    private func operandToken(in tokens: [DisassemblyOperandToken], atX xPos: CGFloat, originX: CGFloat) -> DisassemblyOperandToken? {
        var x = originX
        for token in tokens {
            let w = (token.text as NSString).size(withAttributes: [.font: monoFont]).width
            if xPos >= x && xPos < x + w {
                return token
            }
            x += w
        }
        return nil
    }

    // MARK: - Drawing

    private var truncatingStyle: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        return style
    }()

    override func draw(_ dirtyRect: NSRect) {
        NSColor(calibratedRed: 0.09, green: 0.10, blue: 0.12, alpha: 1.0).setFill()
        dirtyRect.fill()

        let frames = columnLayout.columnFrames(visibleColumns: visibleColumns)
        let flowFrame = frames.first { $0.column == .flow }
        let gutterTotal = flowFrame?.width ?? 0

        if let flowFrame {
            NSColor(calibratedRed: 0.11, green: 0.12, blue: 0.14, alpha: 1.0).setFill()
            NSRect(x: flowFrame.minX, y: dirtyRect.minY, width: flowFrame.width, height: dirtyRect.height).fill()
        }

        // Column guide dividers
        for frame in frames {
            let isResizing = (columnLayout.activeResizeColumn == frame.column)
            let strokeColor: NSColor
            if isResizing {
                strokeColor = NSColor.controlAccentColor.withAlphaComponent(0.55)
            } else if frame.column == .flow {
                strokeColor = NSColor(white: 1.0, alpha: 0.09)
            } else {
                strokeColor = NSColor(white: 1.0, alpha: 0.045)
            }
            strokeColor.setStroke()
            let divider = NSBezierPath()
            divider.lineWidth = isResizing ? 1.5 : 1.0
            let x = floor(frame.maxX) + 0.5
            divider.move(to: NSPoint(x: x, y: dirtyRect.minY))
            divider.line(to: NSPoint(x: x, y: dirtyRect.maxY))
            divider.stroke()
        }

        guard !rows.isEmpty else { return }
        let startRow = max(0, Int(floor(dirtyRect.minY / rowHeight)))
        let endRow = min(rows.count - 1, Int(ceil(dirtyRect.maxY / rowHeight)))

        let addrFrame = frames.first { $0.column == .address }
        let opcodesFrame = frames.first { $0.column == .opcodes }
        let mnFrame = frames.first { $0.column == .mnemonic }
        let operandsFrame = frames.first { $0.column == .operands }
        let docFrame = frames.first { $0.column == .documentation }
        let commentsFrame = frames.first { $0.column == .comments }

        // 1. Draw rows
        if startRow <= endRow {
            for index in startRow...endRow {
                let y = CGFloat(index) * rowHeight
                let rowRect = NSRect(x: gutterTotal, y: y, width: max(0, bounds.width - gutterTotal), height: rowHeight)

                switch rows[index].content {
                case .sourceHeader(let label):
                    NSColor(calibratedRed: 0.15, green: 0.17, blue: 0.21, alpha: 0.9).setFill()
                    rowRect.fill()
                    (label as NSString).draw(at: NSPoint(x: gutterTotal + 4, y: y + 3), withAttributes: [
                        .font: smallMonoFont,
                        .foregroundColor: NSColor(calibratedRed: 0.65, green: 0.82, blue: 0.96, alpha: 0.9)
                    ])

                case .instruction(let row):
                    if row.isActive {
                        NSColor(calibratedRed: 0.16, green: 0.34, blue: 0.56, alpha: 0.52).setFill()
                        rowRect.fill()
                    } else if row.isSelected {
                        NSColor(calibratedRed: 0.24, green: 0.28, blue: 0.36, alpha: 0.55).setFill()
                        rowRect.fill()
                    } else if row.matchesHighlightedSourceLine {
                        NSColor(calibratedRed: 0.90, green: 0.72, blue: 0.25, alpha: 0.12).setFill()
                        rowRect.fill()
                    } else if hoveredRow == index {
                        NSColor(white: 1.0, alpha: 0.035).setFill()
                        rowRect.fill()
                    }

                    // Subtle divider when crossing into a different function symbol
                    if row.startsNewFunction {
                        let sep = NSBezierPath()
                        sep.move(to: NSPoint(x: gutterTotal, y: floor(y) + 0.5))
                        sep.line(to: NSPoint(x: bounds.width, y: floor(y) + 0.5))
                        sep.lineWidth = 1.0
                        NSColor(calibratedRed: 0.48, green: 0.72, blue: 0.96, alpha: 0.32).setStroke()
                        sep.stroke()
                    }

                    // Breakpoint indicator (or faint ghost dot when hovering BP gutter)
                    if row.hasBreakpoint {
                        NSColor.systemRed.setFill()
                        if let flowFrame {
                            NSBezierPath(ovalIn: NSRect(x: flowFrame.minX + 6, y: y + 5, width: 10, height: 10)).fill()
                        } else {
                            NSRect(x: 0, y: y + 2, width: 3, height: rowHeight - 4).fill()
                        }
                    } else if hoveredBPGutterRow == index, let flowFrame {
                        NSColor.systemRed.withAlphaComponent(0.32).setFill()
                        NSBezierPath(ovalIn: NSRect(x: flowFrame.minX + 6, y: y + 5, width: 10, height: 10)).fill()
                    }

                    // PC edge accent when Address column is hidden
                    if row.isActive && addrFrame == nil {
                        NSColor.systemYellow.setFill()
                        NSRect(x: gutterTotal, y: y + 1, width: 3, height: rowHeight - 2).fill()
                    }

                    // Address column
                    if let addrFrame {
                        if row.isActive {
                            let chevron = NSBezierPath()
                            chevron.move(to: NSPoint(x: addrFrame.minX + 3, y: y + 5))
                            chevron.line(to: NSPoint(x: addrFrame.minX + 10, y: y + rowHeight / 2))
                            chevron.line(to: NSPoint(x: addrFrame.minX + 3, y: y + rowHeight - 5))
                            chevron.close()
                            NSColor.systemYellow.setFill()
                            chevron.fill()
                        }

                        let addrRect = NSRect(x: addrFrame.minX + 14, y: y + 2, width: max(4, addrFrame.width - 20), height: rowHeight - 2)
                        (row.addressText as NSString).draw(
                            with: addrRect,
                            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                            attributes: [
                                .font: monoFont,
                                .foregroundColor: row.isActive ? NSColor.systemYellow : NSColor(white: 0.56, alpha: 1.0),
                                .paragraphStyle: truncatingStyle
                            ]
                        )
                    }

                    // Bytes / Opcodes column
                    if let opcodesFrame {
                        let opcodeRect = NSRect(x: opcodesFrame.minX + 8, y: y + 2, width: max(4, opcodesFrame.width - 14), height: rowHeight - 2)
                        (row.opcodes as NSString).draw(
                            with: opcodeRect,
                            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                            attributes: [
                                .font: smallMonoFont,
                                .foregroundColor: NSColor(white: 0.42, alpha: 1.0),
                                .paragraphStyle: truncatingStyle
                            ]
                        )
                    }

                    // Mnemonic column
                    if let mnFrame {
                        let mnRect = NSRect(x: mnFrame.minX + 8, y: y + 2, width: max(4, mnFrame.width - 14), height: rowHeight - 2)
                        (row.mnemonic as NSString).draw(
                            with: mnRect,
                            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                            attributes: [
                                .font: boldMonoFont,
                                .foregroundColor: Self.color(for: row.mnemonicStyle),
                                .paragraphStyle: truncatingStyle
                            ]
                        )
                    }

                    // Operands column (clipped to column width so resizing never bleeds into neighbors)
                    if let operandsFrame {
                        let clipRect = NSRect(x: operandsFrame.minX + 8, y: y, width: max(4, operandsFrame.width - 14), height: rowHeight)
                        NSGraphicsContext.saveGraphicsState()
                        clipRect.clip()
                        drawOperands(row.operands, at: NSPoint(x: operandsFrame.minX + 8, y: y + 2))
                        NSGraphicsContext.restoreGraphicsState()
                    }

                    // Documentation column (syntax + concise summary)
                    if let docFrame, let doc = row.documentation {
                        let docRect = NSRect(x: docFrame.minX + 8, y: y + 2, width: max(4, docFrame.width - 14), height: rowHeight - 2)
                        let attributed = NSMutableAttributedString()
                        attributed.append(NSAttributedString(
                            string: doc.syntax,
                            attributes: [
                                .font: smallMonoFont,
                                .foregroundColor: NSColor(calibratedRed: 0.56, green: 0.80, blue: 0.88, alpha: 0.95)
                            ]
                        ))
                        attributed.append(NSAttributedString(
                            string: "  —  ",
                            attributes: [
                                .font: docSummaryFont,
                                .foregroundColor: NSColor(white: 0.44, alpha: 1.0)
                            ]
                        ))
                        attributed.append(NSAttributedString(
                            string: doc.summary,
                            attributes: [
                                .font: docSummaryFont,
                                .foregroundColor: NSColor(white: 0.78, alpha: 1.0)
                            ]
                        ))
                        attributed.addAttribute(
                            .paragraphStyle,
                            value: truncatingStyle,
                            range: NSRange(location: 0, length: attributed.length)
                        )
                        attributed.draw(
                            with: docRect,
                            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
                        )
                    }

                    // Comments / Branch Evaluation column
                    if let commentsFrame {
                        let clipRect = NSRect(x: commentsFrame.minX + 8, y: y, width: max(4, commentsFrame.width - 12), height: rowHeight)
                        NSGraphicsContext.saveGraphicsState()
                        clipRect.clip()

                        var infoX = commentsFrame.minX + 8
                        if let badge = row.branchBadge {
                            let bg = badge.isTaken ? NSColor.systemGreen.withAlphaComponent(0.22) : NSColor.systemGray.withAlphaComponent(0.22)
                            let fg = badge.isTaken ? NSColor.systemGreen : NSColor(white: 0.65, alpha: 1.0)
                            let size = (badge.text as NSString).size(withAttributes: [.font: smallMonoFont])
                            let pill = NSRect(x: infoX, y: y + 2, width: size.width + 10, height: rowHeight - 4)
                            bg.setFill()
                            NSBezierPath(roundedRect: pill, xRadius: 4, yRadius: 4).fill()
                            (badge.text as NSString).draw(at: NSPoint(x: pill.minX + 5, y: y + 3), withAttributes: [
                                .font: smallMonoFont,
                                .foregroundColor: fg
                            ])
                            infoX += pill.width + 8
                        }

                        if let trailing = row.trailing {
                            let (text, color): (String, NSColor)
                            switch trailing {
                            case .comment(let comment):
                                (text, color) = (comment, NSColor(calibratedRed: 0.48, green: 0.68, blue: 0.56, alpha: 0.9))
                            case .symbol(let symbol):
                                (text, color) = (symbol, NSColor(white: 0.46, alpha: 0.9))
                            }
                            let rect = NSRect(x: infoX, y: y + 2, width: max(4, commentsFrame.maxX - infoX - 6), height: rowHeight - 2)
                            (text as NSString).draw(
                                with: rect,
                                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                attributes: [
                                    .font: smallMonoFont,
                                    .foregroundColor: color,
                                    .paragraphStyle: truncatingStyle
                                ]
                            )
                        }

                        NSGraphicsContext.restoreGraphicsState()
                    }
                }
            }
        }

        // 2. Draw OllyDbg/x64dbg Jump Arrows in the Flow gutter
        if let flowFrame {
            drawJumpArrows(in: dirtyRect, flowFrame: flowFrame)
        }
    }

    private func drawJumpArrows(in dirtyRect: NSRect, flowFrame: ColumnFrame) {
        let bpRight = flowFrame.minX + bpGutterWidth
        let rightEdge = flowFrame.maxX - 5
        guard rightEdge > bpRight + 4 else { return }
        let laneSpacing: CGFloat = 9.0

        NSGraphicsContext.saveGraphicsState()
        NSRect(x: bpRight, y: dirtyRect.minY, width: max(0, flowFrame.maxX - bpRight), height: dirtyRect.height).clip()

        for arrow in model.arrows {
            let y1 = CGFloat(arrow.sourceRow) * rowHeight + rowHeight * 0.5
            let laneX = max(bpRight + 5, rightEdge - CGFloat(arrow.lane + 1) * laneSpacing)
            let color = Self.color(for: arrow)

            // Calls whose target is outside the listing: a short stub that leaves the source
            // row and points toward the callee (up = lower address, down = higher address).
            if arrow.isOffListingStub {
                if y1 < dirtyRect.minY - rowHeight || y1 > dirtyRect.maxY + rowHeight { continue }
                let dir: CGFloat = arrow.pointsUp ? -1 : 1
                let tipY = y1 + dir * rowHeight * 0.45

                let stub = NSBezierPath()
                stub.lineWidth = arrow.isActive ? 2.0 : 1.15
                stub.lineJoinStyle = .round
                stub.move(to: NSPoint(x: rightEdge, y: y1))
                stub.line(to: NSPoint(x: laneX, y: y1))
                stub.line(to: NSPoint(x: laneX, y: tipY))
                color.setStroke()
                stub.stroke()

                let head = NSBezierPath()
                head.move(to: NSPoint(x: laneX, y: tipY + dir * 3.5))
                head.line(to: NSPoint(x: laneX - 3, y: tipY - dir * 1.0))
                head.line(to: NSPoint(x: laneX + 3, y: tipY - dir * 1.0))
                head.close()
                color.setFill()
                head.fill()
                continue
            }

            let y2 = CGFloat(arrow.endRow) * rowHeight + rowHeight * 0.5
            if max(y1, y2) < dirtyRect.minY - 20 || min(y1, y2) > dirtyRect.maxY + 20 { continue }

            let path = NSBezierPath()
            path.lineWidth = arrow.isActive ? 2.0 : 1.15
            path.lineJoinStyle = .round
            path.move(to: NSPoint(x: rightEdge, y: y1))
            path.line(to: NSPoint(x: laneX, y: y1))
            path.line(to: NSPoint(x: laneX, y: y2))
            path.line(to: NSPoint(x: rightEdge - 2, y: y2))
            if arrow.isDashed {
                let pattern: [CGFloat] = [3, 2]
                path.setLineDash(pattern, count: 2, phase: 0)
            }
            color.setStroke()
            path.stroke()

            if arrow.hasArrowhead {
                let head = NSBezierPath()
                head.move(to: NSPoint(x: rightEdge, y: y2))
                head.line(to: NSPoint(x: rightEdge - 5, y: y2 - 3.2))
                head.line(to: NSPoint(x: rightEdge - 5, y: y2 + 3.2))
                head.close()
                color.setFill()
                head.fill()
            }
        }

        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawOperands(_ tokens: [DisassemblyOperandToken], at origin: NSPoint) {
        var x = origin.x
        for token in tokens {
            let attrs: [NSAttributedString.Key: Any] = [.font: monoFont, .foregroundColor: Self.color(for: token.style)]
            let size = (token.text as NSString).size(withAttributes: attrs)

            if token.isHighlighted {
                NSColor.systemYellow.withAlphaComponent(0.28).setFill()
                NSBezierPath(roundedRect: NSRect(x: x - 1, y: origin.y, width: size.width + 2, height: rowHeight - 4), xRadius: 3, yRadius: 3).fill()
            }

            (token.text as NSString).draw(at: NSPoint(x: x, y: origin.y), withAttributes: attrs)
            x += size.width
        }
    }

    // MARK: - Style roles → colours

    private static func color(for style: OperandTokenKind) -> NSColor {
        switch style {
        case .immediate:   return NSColor(calibratedRed: 0.62, green: 0.85, blue: 0.60, alpha: 1.0)
        case .punctuation: return NSColor(white: 0.60, alpha: 1.0)
        case .identifier:  return NSColor(calibratedRed: 0.76, green: 0.84, blue: 0.98, alpha: 1.0)
        }
    }

    private static func color(for style: MnemonicKind) -> NSColor {
        switch style {
        case .return:  return NSColor(calibratedRed: 0.96, green: 0.45, blue: 0.48, alpha: 1.0)
        case .call:    return NSColor(calibratedRed: 0.40, green: 0.84, blue: 0.96, alpha: 1.0)
        case .branch:  return NSColor(calibratedRed: 0.98, green: 0.70, blue: 0.32, alpha: 1.0)
        case .compare: return NSColor(calibratedRed: 0.84, green: 0.60, blue: 0.98, alpha: 1.0)
        case .system:  return NSColor(calibratedRed: 0.98, green: 0.50, blue: 0.78, alpha: 1.0)
        case .other:   return NSColor(calibratedRed: 0.56, green: 0.78, blue: 0.98, alpha: 1.0)
        }
    }

    private static func color(for arrow: JumpArrowViewModel) -> NSColor {
        switch (arrow.role, arrow.isActive) {
        case (.call, true):      return .systemPurple
        case (.call, false):     return NSColor(calibratedRed: 0.72, green: 0.55, blue: 0.95, alpha: 0.65)
        case (.notTaken, _):     return .systemGray
        case (.backward, true):  return .systemOrange
        case (.forward, true):   return .systemGreen
        case (.backward, false): return NSColor(calibratedRed: 0.92, green: 0.55, blue: 0.25, alpha: 0.55)
        case (.forward, false):  return NSColor(calibratedRed: 0.45, green: 0.72, blue: 0.96, alpha: 0.50)
        }
    }
}
