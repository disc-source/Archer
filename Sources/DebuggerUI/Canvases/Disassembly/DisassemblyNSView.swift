import SwiftUI
import AppKit
import DebuggerCore

// MARK: - Virtualized Disassembly Canvas

final class DisassemblyNSView: NSView {
    let rowHeight: CGFloat = 20.0
    let bpGutterWidth: CGFloat = 22.0
    let columnLayout: DisassemblyColumnLayout

    /// Everything the canvas renders; set by `DisassemblyContainerView`.
    var model = DisassemblyCanvasModel.empty {
        didSet {
            if model.registers != oldValue.registers {
                registerResolver = DisassemblyRegisterResolver(registers: model.registers)
            }
        }
    }
    var documentationByAddress: [Address: InstructionDocumentation] = [:]
    var onAction: ((DisassemblyCanvasAction) -> Void)?

    // Convenience accessors used throughout drawing and hit-testing.
    var items: [DisassemblyItem] { model.items }
    var activePC: Address? { model.activePC }
    var visibleColumns: Set<DisassemblyColumn> { model.visibleColumns }
    private var branchArrows: [BranchArrow] { model.branchArrows }
    private var selectedAddress: Address? { model.selectedAddress }
    private var highlightedSourceLine: Int? { model.highlightedSourceLine }
    private var highlightedToken: String? { model.highlightedToken }
    private var breakpointAddresses: Set<Address> { model.breakpointAddresses }
    private var addressWidth: Int { model.addressWidth }
    private var pointerWidthBytes: Int { model.architecture.pointerWidthBytes }

    let monoFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    let boldMonoFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold)
    let smallMonoFont = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
    let docSummaryFont = NSFont.systemFont(ofSize: 11.5, weight: .regular)

    private var hoverTrackingArea: NSTrackingArea?
    private var lastTooltipKey: String?
    private var hoveredRow: Int?
    private var hoveredBPGutterRow: Int?
    private var registerResolver = DisassemblyRegisterResolver(registers: [])
    private var contextMenuInstruction: DisassemblyInstruction?
    private var contextMenuBranchTarget: Address?

    override var isFlipped: Bool { true }

    init(columnLayout: DisassemblyColumnLayout) {
        self.columnLayout = columnLayout
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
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

    override func mouseMoved(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        let frames = columnLayout.columnFrames(visibleColumns: visibleColumns)
        let flowFrame = frames.first { $0.column == .flow }

        let validRow = DisassemblyCanvasLayout.row(atY: pt.y, rowHeight: rowHeight, rowCount: items.count)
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

        guard let row = validRow, case .instruction(let ins) = items[row].kind else {
            clearTooltipIfNeeded()
            return
        }

        // 1. Live register value tooltip when hovering a register token in the Operands column
        if let operandsFrame = frames.first(where: { $0.column == .operands }),
           pt.x >= operandsFrame.minX && pt.x < operandsFrame.maxX {
            if let token = operandToken(in: ins.operandTokens, atX: pt.x, originX: operandsFrame.minX + 8),
               let reg = registerResolver.register(forToken: token) {
                let key = "reg:\(row):\(token.lowercased()):\(reg.rawHex)"
                guard key != lastTooltipKey else { return }
                lastTooltipKey = key
                self.toolTip = DisassemblyTooltip.register(token: token, register: reg, pointerWidthBytes: pointerWidthBytes)
                return
            }
        }

        // 2. Instruction documentation tooltip when hovering Mnemonic or Documentation column
        guard let doc = documentationByAddress[ins.address] else {
            clearTooltipIfNeeded()
            return
        }

        let inDoc = frames.first { $0.column == .documentation }.map { pt.x >= $0.minX && pt.x < $0.maxX } ?? false
        let inMnemonic = frames.first { $0.column == .mnemonic }.map { pt.x >= $0.minX && pt.x < $0.maxX } ?? false

        guard inDoc || inMnemonic else {
            clearTooltipIfNeeded()
            return
        }

        let key = "\(ins.address.rawValue):\(doc.mnemonic)"
        guard key != lastTooltipKey else { return }
        lastTooltipKey = key

        self.toolTip = DisassemblyTooltip.documentation(doc)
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
        if lastTooltipKey != nil || self.toolTip != nil {
            lastTooltipKey = nil
            self.toolTip = nil
        }
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        guard let row = DisassemblyCanvasLayout.row(atY: pt.y, rowHeight: rowHeight, rowCount: items.count),
              case .instruction(let ins) = items[row].kind
        else { return }

        let flowFrame = columnLayout.frame(for: .flow, visibleColumns: visibleColumns)
        if let flowFrame, pt.x >= flowFrame.minX && pt.x < flowFrame.minX + bpGutterWidth {
            onAction?(.toggleBreakpoint(ins.address))
            return
        }

        onAction?(.selectInstruction(ins))

        // Double-click or Cmd-click follows a branch/call target address
        if event.clickCount == 2 || event.modifierFlags.contains(.command) {
            if let arrow = branchArrows.first(where: { $0.sourceAddress == ins.address }) {
                onAction?(.followAddress(arrow.targetAddress))
                return
            }
        }

        // Exact token click hit-testing in Operands column
        if let operandsFrame = columnLayout.frame(for: .operands, visibleColumns: visibleColumns),
           pt.x >= operandsFrame.minX && pt.x < operandsFrame.maxX {
            if let clicked = operandToken(in: ins.operandTokens, atX: pt.x, originX: operandsFrame.minX + 8),
               OperandTokenKind(clicked) != .punctuation {
                onAction?(.highlightToken(DisassemblyTokenHighlight.toggled(clicked: clicked, current: highlightedToken)))
            }
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let pt = convert(event.locationInWindow, from: nil)
        guard let row = DisassemblyCanvasLayout.row(atY: pt.y, rowHeight: rowHeight, rowCount: items.count),
              case .instruction(let ins) = items[row].kind
        else { return nil }

        onAction?(.selectInstruction(ins))
        let menuModel = DisassemblyContextMenuModel(instruction: ins, model: model)
        contextMenuInstruction = ins
        contextMenuBranchTarget = menuModel.followTarget

        let menu = NSMenu(title: "Disassembly")
        func add(_ title: String, _ action: Selector) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }

        add(menuModel.breakpointTitle, #selector(contextToggleBreakpoint))
        if menuModel.showsRunToCursor { add("Run to Cursor", #selector(contextRunToCursor)) }
        if menuModel.showsSetProgramCounter { add("Set Program Counter Here", #selector(contextSetPC)) }
        menu.addItem(.separator())
        if let title = menuModel.followTitle { add(title, #selector(contextFollowTarget)) }
        if let title = menuModel.hexTitle { add(title, #selector(contextInspectHex)) }
        menu.addItem(.separator())
        add("Copy Address", #selector(contextCopyAddress))
        add("Copy Instruction", #selector(contextCopyInstruction))
        return menu
    }

    @objc private func contextToggleBreakpoint() {
        if let ins = contextMenuInstruction { onAction?(.toggleBreakpoint(ins.address)) }
    }

    @objc private func contextRunToCursor() {
        if let ins = contextMenuInstruction { onAction?(.runToAddress(ins.address)) }
    }

    @objc private func contextSetPC() {
        if let ins = contextMenuInstruction { onAction?(.setProgramCounter(ins.address)) }
    }

    @objc private func contextFollowTarget() {
        if let target = contextMenuBranchTarget { onAction?(.followAddress(target)) }
    }

    @objc private func contextInspectHex() {
        if let ins = contextMenuInstruction { onAction?(.followInHex(ins.address)) }
    }

    @objc private func contextCopyAddress() {
        guard let ins = contextMenuInstruction else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(ins.address.shortHex, forType: .string)
    }

    @objc private func contextCopyInstruction() {
        guard let ins = contextMenuInstruction else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("\(ins.address.shortHex)  \(ins.fullText)", forType: .string)
    }

    private func operandToken(in tokens: [String], atX xPos: CGFloat, originX: CGFloat) -> String? {
        var x = originX
        for token in tokens {
            let w = (token as NSString).size(withAttributes: [.font: monoFont]).width
            if xPos >= x && xPos < x + w {
                return token
            }
            x += w
        }
        return nil
    }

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

        guard !items.isEmpty else { return }
        let startRow = max(0, Int(floor(dirtyRect.minY / rowHeight)))
        let endRow = min(items.count - 1, Int(ceil(dirtyRect.maxY / rowHeight)))

        let addrFrame = frames.first { $0.column == .address }
        let opcodesFrame = frames.first { $0.column == .opcodes }
        let mnFrame = frames.first { $0.column == .mnemonic }
        let operandsFrame = frames.first { $0.column == .operands }
        let docFrame = frames.first { $0.column == .documentation }
        let commentsFrame = frames.first { $0.column == .comments }

        // 1. Draw rows
        if startRow <= endRow {
            for row in startRow...endRow {
                let y = CGFloat(row) * rowHeight
                let rowRect = NSRect(x: gutterTotal, y: y, width: max(0, bounds.width - gutterTotal), height: rowHeight)

                switch items[row].kind {
                case .sourceHeader(let file, let line, let text):
                    NSColor(calibratedRed: 0.15, green: 0.17, blue: 0.21, alpha: 0.9).setFill()
                    rowRect.fill()
                    let label = DisassemblyRowText.sourceHeader(file: file, line: line, text: text)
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
                    } else if hoveredRow == row {
                        NSColor(white: 1.0, alpha: 0.035).setFill()
                        rowRect.fill()
                    }

                    // Subtle divider when crossing into a different function symbol
                    if DisassemblyRowText.startsNewFunction(at: row, in: items) {
                        let sep = NSBezierPath()
                        sep.move(to: NSPoint(x: gutterTotal, y: floor(y) + 0.5))
                        sep.line(to: NSPoint(x: bounds.width, y: floor(y) + 0.5))
                        sep.lineWidth = 1.0
                        NSColor(calibratedRed: 0.48, green: 0.72, blue: 0.96, alpha: 0.32).setStroke()
                        sep.stroke()
                    }

                    // Breakpoint indicator (or faint ghost dot when hovering BP gutter)
                    if breakpointAddresses.contains(ins.address) {
                        NSColor.systemRed.setFill()
                        if let flowFrame {
                            NSBezierPath(ovalIn: NSRect(x: flowFrame.minX + 6, y: y + 5, width: 10, height: 10)).fill()
                        } else {
                            NSRect(x: 0, y: y + 2, width: 3, height: rowHeight - 4).fill()
                        }
                    } else if hoveredBPGutterRow == row, let flowFrame {
                        NSColor.systemRed.withAlphaComponent(0.32).setFill()
                        NSBezierPath(ovalIn: NSRect(x: flowFrame.minX + 6, y: y + 5, width: 10, height: 10)).fill()
                    }

                    // PC edge accent when Address column is hidden
                    if isPC && addrFrame == nil {
                        NSColor.systemYellow.setFill()
                        NSRect(x: gutterTotal, y: y + 1, width: 3, height: rowHeight - 2).fill()
                    }

                    // Address column
                    if let addrFrame {
                        if isPC {
                            let chevron = NSBezierPath()
                            chevron.move(to: NSPoint(x: addrFrame.minX + 3, y: y + 5))
                            chevron.line(to: NSPoint(x: addrFrame.minX + 10, y: y + rowHeight / 2))
                            chevron.line(to: NSPoint(x: addrFrame.minX + 3, y: y + rowHeight - 5))
                            chevron.close()
                            NSColor.systemYellow.setFill()
                            chevron.fill()
                        }

                        let addrText = ins.address.formattedHex(width: addressWidth, prefix: false) as NSString
                        let addrRect = NSRect(x: addrFrame.minX + 14, y: y + 2, width: max(4, addrFrame.width - 20), height: rowHeight - 2)
                        addrText.draw(
                            with: addrRect,
                            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                            attributes: [
                                .font: monoFont,
                                .foregroundColor: isPC ? NSColor.systemYellow : NSColor(white: 0.56, alpha: 1.0),
                                .paragraphStyle: truncatingStyle
                            ]
                        )
                    }

                    // Bytes / Opcodes column
                    if let opcodesFrame {
                        let opcodeRect = NSRect(x: opcodesFrame.minX + 8, y: y + 2, width: max(4, opcodesFrame.width - 14), height: rowHeight - 2)
                        (ins.opcodes as NSString).draw(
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
                        let mnColor = mnemonicColor(ins.mnemonic)
                        let mnRect = NSRect(x: mnFrame.minX + 8, y: y + 2, width: max(4, mnFrame.width - 14), height: rowHeight - 2)
                        (ins.mnemonic as NSString).draw(
                            with: mnRect,
                            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                            attributes: [
                                .font: boldMonoFont,
                                .foregroundColor: mnColor,
                                .paragraphStyle: truncatingStyle
                            ]
                        )
                    }

                    // Operands column (clipped to column width so resizing never bleeds into neighbors)
                    if let operandsFrame {
                        let clipRect = NSRect(x: operandsFrame.minX + 8, y: y, width: max(4, operandsFrame.width - 14), height: rowHeight)
                        NSGraphicsContext.saveGraphicsState()
                        clipRect.clip()
                        _ = drawOperands(ins.operandTokens, at: NSPoint(x: operandsFrame.minX + 8, y: y + 2))
                        NSGraphicsContext.restoreGraphicsState()
                    }

                    // Documentation column (syntax + concise summary)
                    if let docFrame, let doc = documentationByAddress[ins.address] {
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
                        if let branchBadge = DisassemblyRowText.branchBadge(for: ins.address, arrows: branchArrows) {
                            let badge = branchBadge.text
                            let isTaken = branchBadge.isTaken
                            let bg = isTaken ? NSColor.systemGreen.withAlphaComponent(0.22) : NSColor.systemGray.withAlphaComponent(0.22)
                            let fg = isTaken ? NSColor.systemGreen : NSColor(white: 0.65, alpha: 1.0)
                            let size = (badge as NSString).size(withAttributes: [.font: smallMonoFont])
                            let pill = NSRect(x: infoX, y: y + 2, width: size.width + 10, height: rowHeight - 4)
                            bg.setFill()
                            NSBezierPath(roundedRect: pill, xRadius: 4, yRadius: 4).fill()
                            (badge as NSString).draw(at: NSPoint(x: pill.minX + 5, y: y + 3), withAttributes: [
                                .font: smallMonoFont,
                                .foregroundColor: fg
                            ])
                            infoX += pill.width + 8
                        }

                        if let comment = ins.comment, !comment.isEmpty {
                            let remainingW = max(4, commentsFrame.maxX - infoX - 6)
                            let commentRect = NSRect(x: infoX, y: y + 2, width: remainingW, height: rowHeight - 2)
                            ("; " + comment as NSString).draw(
                                with: commentRect,
                                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                attributes: [
                                    .font: smallMonoFont,
                                    .foregroundColor: NSColor(calibratedRed: 0.48, green: 0.68, blue: 0.56, alpha: 0.9),
                                    .paragraphStyle: truncatingStyle
                                ]
                            )
                        } else if let fn = ins.functionName, !fn.isEmpty {
                            let symText = DisassemblyRowText.symbol(function: fn, offset: ins.functionOffset)
                            let remainingW = max(4, commentsFrame.maxX - infoX - 6)
                            let symRect = NSRect(x: infoX, y: y + 2, width: remainingW, height: rowHeight - 2)
                            (symText as NSString).draw(
                                with: symRect,
                                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                attributes: [
                                    .font: smallMonoFont,
                                    .foregroundColor: NSColor(white: 0.46, alpha: 0.9),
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

        for arrow in branchArrows {
            let isActive = (arrow.sourceAddress == activePC || arrow.sourceAddress == selectedAddress)
            let y1 = CGFloat(arrow.sourceRow) * rowHeight + rowHeight * 0.5
            let laneX = max(bpRight + 5, rightEdge - CGFloat(arrow.lane + 1) * laneSpacing)

            // Calls whose target is outside the loaded window: draw a short stub that leaves the
            // source row and points toward the callee (up = lower address, down = higher address).
            if arrow.kind == .call && arrow.targetRow == nil {
                if y1 < dirtyRect.minY - rowHeight || y1 > dirtyRect.maxY + rowHeight { continue }
                let color = isActive
                    ? NSColor.systemPurple
                    : NSColor(calibratedRed: 0.72, green: 0.55, blue: 0.95, alpha: 0.65)
                let dir: CGFloat = arrow.isBackward ? -1 : 1
                let tipY = y1 + dir * rowHeight * 0.45

                let stub = NSBezierPath()
                stub.lineWidth = isActive ? 2.0 : 1.15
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

            let targetRow = arrow.targetRow ?? (arrow.isBackward ? 0 : max(0, items.count - 1))
            let y2 = CGFloat(targetRow) * rowHeight + rowHeight * 0.5

            let minY = min(y1, y2)
            let maxY = max(y1, y2)
            if maxY < dirtyRect.minY - 20 || minY > dirtyRect.maxY + 20 { continue }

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
            if arrow.kind == .call {
                color = isActive
                    ? NSColor.systemPurple
                    : NSColor(calibratedRed: 0.72, green: 0.55, blue: 0.95, alpha: 0.65)
            } else if isActive {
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

        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawOperands(_ tokens: [String], at origin: NSPoint) -> CGFloat {
        var x = origin.x
        let hlLower = highlightedToken?.lowercased()
        for token in tokens {
            let lower = token.lowercased()
            let color: NSColor
            switch OperandTokenKind(token) {
            case .immediate:   color = NSColor(calibratedRed: 0.62, green: 0.85, blue: 0.60, alpha: 1.0)
            case .punctuation: color = NSColor(white: 0.60, alpha: 1.0)
            case .identifier:  color = NSColor(calibratedRed: 0.76, green: 0.84, blue: 0.98, alpha: 1.0)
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
        switch MnemonicKind(mnemonic) {
        case .return:  return NSColor(calibratedRed: 0.96, green: 0.45, blue: 0.48, alpha: 1.0)
        case .call:    return NSColor(calibratedRed: 0.40, green: 0.84, blue: 0.96, alpha: 1.0)
        case .branch:  return NSColor(calibratedRed: 0.98, green: 0.70, blue: 0.32, alpha: 1.0)
        case .compare: return NSColor(calibratedRed: 0.84, green: 0.60, blue: 0.98, alpha: 1.0)
        case .system:  return NSColor(calibratedRed: 0.98, green: 0.50, blue: 0.78, alpha: 1.0)
        case .other:   return NSColor(calibratedRed: 0.56, green: 0.78, blue: 0.98, alpha: 1.0)
        }
    }
}
