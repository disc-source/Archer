import SwiftUI
import AppKit
import DebuggerCore

/// AppKit-backed OllyDbg/x64dbg-style Disassembly canvas with sticky resizable column headers,
/// Bezier jump arrows, taken/not-taken badges, and token highlighting.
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

    public func makeNSView(context: Context) -> DisassemblyContainerView {
        DisassemblyContainerView()
    }

    public func updateNSView(_ container: DisassemblyContainerView, context: Context) {
        container.update(
            items: items,
            branchArrows: branchArrows,
            activePC: activePC,
            selectedAddress: selectedAddress,
            highlightedSourceLine: highlightedSourceLine,
            highlightedToken: highlightedToken,
            breakpointAddresses: breakpointAddresses,
            showOpcodes: showOpcodes,
            addressWidth: addressWidth,
            onSelectInstruction: onSelectInstruction,
            onToggleBreakpoint: onToggleBreakpoint,
            onHighlightToken: onHighlightToken,
            onFollowAddress: onFollowAddress
        )
    }
}

// MARK: - Shared Column Layout Model

enum DisassemblyColumn: CaseIterable, Equatable {
    case flow
    case address
    case opcodes
    case mnemonic
    case operands
    case comments

    var title: String {
        switch self {
        case .flow: return "Flow"
        case .address: return "Address"
        case .opcodes: return "Bytes"
        case .mnemonic: return "Mnemonic"
        case .operands: return "Operands"
        case .comments: return "Comments"
        }
    }

    var minWidth: CGFloat {
        switch self {
        case .flow: return 48
        case .address: return 64
        case .opcodes: return 56
        case .mnemonic: return 52
        case .operands: return 90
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
        .comments: 240
    ]
    private var customWidths: [DisassemblyColumn: CGFloat] = [:]

    var activeResizeColumn: DisassemblyColumn?

    func visibleColumns(showOpcodes: Bool) -> [DisassemblyColumn] {
        showOpcodes
            ? [.flow, .address, .opcodes, .mnemonic, .operands, .comments]
            : [.flow, .address, .mnemonic, .operands, .comments]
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

    func updateAutoWidths(
        items: [DisassemblyItem],
        addressWidth: Int,
        monoFont: NSFont,
        boldMonoFont: NSFont,
        smallMonoFont: NSFont
    ) {
        let addrSample = String(repeating: "0", count: max(addressWidth, 8)) as NSString
        autoWidths[.address] = ceil(addrSample.size(withAttributes: [.font: monoFont]).width) + 28

        var maxOpcodeW: CGFloat = 84
        var maxMnemonicW: CGFloat = 56
        var maxOperandsW: CGFloat = 200
        let smallAttrs: [NSAttributedString.Key: Any] = [.font: smallMonoFont]
        let boldAttrs: [NSAttributedString.Key: Any] = [.font: boldMonoFont]
        let monoAttrs: [NSAttributedString.Key: Any] = [.font: monoFont]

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
            }
        }

        autoWidths[.opcodes] = min(220, max(96, ceil(maxOpcodeW) + 20))
        autoWidths[.mnemonic] = min(124, max(76, ceil(maxMnemonicW) + 18))
        autoWidths[.operands] = min(380, max(220, ceil(maxOperandsW) + 24))
    }

    func columnFrames(showOpcodes: Bool) -> [ColumnFrame] {
        var x: CGFloat = 0
        var frames: [ColumnFrame] = []
        for col in visibleColumns(showOpcodes: showOpcodes) {
            let w = width(for: col)
            frames.append(ColumnFrame(column: col, minX: x, width: w))
            x += w
        }
        return frames
    }

    func frame(for column: DisassemblyColumn, showOpcodes: Bool) -> ColumnFrame? {
        columnFrames(showOpcodes: showOpcodes).first { $0.column == column }
    }

    func totalWidth(showOpcodes: Bool) -> CGFloat {
        visibleColumns(showOpcodes: showOpcodes).reduce(0) { $0 + width(for: $1) }
    }
}

// MARK: - Container View (Pinned Header + Scrollable Canvas)

public final class DisassemblyContainerView: NSView {
    private let headerHeight: CGFloat = 26.0
    private let columnLayout = DisassemblyColumnLayout()
    private let headerView: DisassemblyHeaderNSView
    private let scrollView: NSScrollView
    private let canvas: DisassemblyNSView

    override public var isFlipped: Bool { true }

    public override init(frame frameRect: NSRect) {
        self.headerView = DisassemblyHeaderNSView(columnLayout: columnLayout)
        self.scrollView = NSScrollView()
        self.canvas = DisassemblyNSView(columnLayout: columnLayout)
        super.init(frame: frameRect)

        headerView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = NSColor(calibratedRed: 0.09, green: 0.10, blue: 0.12, alpha: 1.0)
        scrollView.documentView = canvas
        scrollView.contentView.postsBoundsChangedNotifications = true

        headerView.onColumnsChanged = { [weak self] in
            self?.updateCanvasGeometry()
        }

        addSubview(headerView)
        addSubview(scrollView)

        NSLayoutConstraint.activate([
            headerView.topAnchor.constraint(equalTo: topAnchor),
            headerView.leadingAnchor.constraint(equalTo: leadingAnchor),
            headerView.trailingAnchor.constraint(equalTo: trailingAnchor),
            headerView.heightAnchor.constraint(equalToConstant: headerHeight),

            scrollView.topAnchor.constraint(equalTo: headerView.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(clipBoundsDidChange(_:)),
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func clipBoundsDidChange(_ notification: Notification) {
        headerView.horizontalScrollOffset = scrollView.contentView.bounds.origin.x
        headerView.needsDisplay = true
    }

    public override func layout() {
        super.layout()
        headerView.horizontalScrollOffset = scrollView.contentView.bounds.origin.x
        updateCanvasGeometry()
    }

    func update(
        items: [DisassemblyItem],
        branchArrows: [BranchArrow],
        activePC: Address?,
        selectedAddress: Address?,
        highlightedSourceLine: Int?,
        highlightedToken: String?,
        breakpointAddresses: Set<Address>,
        showOpcodes: Bool,
        addressWidth: Int,
        onSelectInstruction: @escaping (DisassemblyInstruction) -> Void,
        onToggleBreakpoint: @escaping (Address) -> Void,
        onHighlightToken: @escaping (String?) -> Void,
        onFollowAddress: @escaping (Address) -> Void
    ) {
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

        headerView.showOpcodes = showOpcodes

        columnLayout.updateAutoWidths(
            items: items,
            addressWidth: addressWidth,
            monoFont: canvas.monoFont,
            boldMonoFont: canvas.boldMonoFont,
            smallMonoFont: canvas.smallMonoFont
        )

        updateCanvasGeometry()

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

    private func updateCanvasGeometry() {
        let minWidth = max(scrollView.contentSize.width, columnLayout.totalWidth(showOpcodes: canvas.showOpcodes) + 24)
        let height = max(scrollView.contentSize.height, CGFloat(max(canvas.items.count, 1)) * canvas.rowHeight + 24)
        if canvas.frame.width != minWidth || canvas.frame.height != height {
            canvas.frame = NSRect(x: 0, y: 0, width: minWidth, height: height)
        }
        headerView.horizontalScrollOffset = scrollView.contentView.bounds.origin.x
        headerView.needsDisplay = true
        canvas.needsDisplay = true
    }
}

// MARK: - Sticky Resizable Column Header View

final class DisassemblyHeaderNSView: NSView {
    let columnLayout: DisassemblyColumnLayout
    var showOpcodes: Bool = true
    var horizontalScrollOffset: CGFloat = 0
    var onColumnsChanged: (() -> Void)?

    private var hoveredDivider: DisassemblyColumn?
    private var resizingColumn: DisassemblyColumn?
    private var dragStartWindowX: CGFloat = 0
    private var dragStartWidth: CGFloat = 0
    private var cursorPushed = false
    private var trackingArea: NSTrackingArea?

    private let headerFont = NSFont.systemFont(ofSize: 11, weight: .semibold)
    private let hitTolerance: CGFloat = 5.0
    private let truncatingStyle: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        return style
    }()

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
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    private func dividerColumn(at viewX: CGFloat) -> DisassemblyColumn? {
        let contentX = viewX + horizontalScrollOffset
        let frames = columnLayout.columnFrames(showOpcodes: showOpcodes)
        var best: (column: DisassemblyColumn, distance: CGFloat)?
        for frame in frames {
            let dist = abs(contentX - frame.maxX)
            if dist <= hitTolerance {
                if best == nil || dist < best!.distance {
                    best = (frame.column, dist)
                }
            }
        }
        return best?.column
    }

    override func mouseMoved(with event: NSEvent) {
        guard resizingColumn == nil else { return }
        let pt = convert(event.locationInWindow, from: nil)
        let hit = dividerColumn(at: pt.x)
        if hit != hoveredDivider {
            hoveredDivider = hit
            needsDisplay = true
        }
        if hit != nil {
            NSCursor.resizeLeftRight.set()
        } else {
            NSCursor.arrow.set()
        }
    }

    override func mouseExited(with event: NSEvent) {
        guard resizingColumn == nil else { return }
        if hoveredDivider != nil {
            hoveredDivider = nil
            needsDisplay = true
        }
        NSCursor.arrow.set()
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        guard let col = dividerColumn(at: pt.x) else { return }

        // Double-click a column divider to reset that column back to auto-fit width
        if event.clickCount == 2 {
            columnLayout.resetWidth(for: col)
            onColumnsChanged?()
            return
        }

        resizingColumn = col
        columnLayout.activeResizeColumn = col
        dragStartWindowX = event.locationInWindow.x
        dragStartWidth = columnLayout.width(for: col)
        if !cursorPushed {
            NSCursor.resizeLeftRight.push()
            cursorPushed = true
        }
        onColumnsChanged?()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let col = resizingColumn else { return }
        let delta = event.locationInWindow.x - dragStartWindowX
        columnLayout.setCustomWidth(dragStartWidth + delta, for: col)
        onColumnsChanged?()
    }

    override func mouseUp(with event: NSEvent) {
        guard resizingColumn != nil else { return }
        resizingColumn = nil
        columnLayout.activeResizeColumn = nil
        if cursorPushed {
            NSCursor.pop()
            cursorPushed = false
        }
        let pt = convert(event.locationInWindow, from: nil)
        hoveredDivider = bounds.contains(pt) ? dividerColumn(at: pt.x) : nil
        if hoveredDivider != nil {
            NSCursor.resizeLeftRight.set()
        } else {
            NSCursor.arrow.set()
        }
        onColumnsChanged?()
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(calibratedRed: 0.14, green: 0.15, blue: 0.19, alpha: 1.0).setFill()
        dirtyRect.fill()

        let frames = columnLayout.columnFrames(showOpcodes: showOpcodes)
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: headerFont,
            .foregroundColor: NSColor(white: 0.84, alpha: 1.0),
            .paragraphStyle: truncatingStyle
        ]

        for frame in frames {
            let drawX = frame.minX - horizontalScrollOffset
            let rightEdge = frame.maxX - horizontalScrollOffset

            if rightEdge < dirtyRect.minX - 2 || drawX > dirtyRect.maxX + 2 {
                continue
            }

            let leftInset: CGFloat = (frame.column == .address) ? 14 : 8
            let textWidth = max(0, frame.width - leftInset - 8)
            if textWidth > 4 {
                let textRect = NSRect(x: drawX + leftInset, y: 5, width: textWidth, height: bounds.height - 8)
                (frame.column.title as NSString).draw(
                    with: textRect,
                    options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                    attributes: titleAttrs
                )
            }

            let isActive = (resizingColumn == frame.column || hoveredDivider == frame.column)
            let sepColor = isActive
                ? NSColor.controlAccentColor
                : NSColor(white: 1.0, alpha: 0.18)
            sepColor.setStroke()

            let sep = NSBezierPath()
            sep.lineWidth = isActive ? 1.5 : 1.0
            let lineX = floor(rightEdge) + 0.5
            sep.move(to: NSPoint(x: lineX, y: 4))
            sep.line(to: NSPoint(x: lineX, y: bounds.height - 4))
            sep.stroke()
        }

        // Bottom hairline separating header from disassembly rows
        NSColor(white: 1.0, alpha: 0.18).setStroke()
        let bottom = NSBezierPath()
        bottom.lineWidth = 1.0
        bottom.move(to: NSPoint(x: dirtyRect.minX, y: bounds.height - 0.5))
        bottom.line(to: NSPoint(x: dirtyRect.maxX, y: bounds.height - 0.5))
        bottom.stroke()
    }
}

// MARK: - Virtualized Disassembly Canvas

final class DisassemblyNSView: NSView {
    let rowHeight: CGFloat = 20.0
    let bpGutterWidth: CGFloat = 22.0
    let columnLayout: DisassemblyColumnLayout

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

    let monoFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    let boldMonoFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold)
    let smallMonoFont = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)

    override var isFlipped: Bool { true }

    init(columnLayout: DisassemblyColumnLayout) {
        self.columnLayout = columnLayout
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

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
        if let operandsFrame = columnLayout.frame(for: .operands, showOpcodes: showOpcodes),
           pt.x >= operandsFrame.minX && pt.x < operandsFrame.maxX {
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

    override func draw(_ dirtyRect: NSRect) {
        NSColor(calibratedRed: 0.09, green: 0.10, blue: 0.12, alpha: 1.0).setFill()
        dirtyRect.fill()

        let frames = columnLayout.columnFrames(showOpcodes: showOpcodes)
        let flowFrame = frames.first { $0.column == .flow }
        let gutterTotal = flowFrame?.width ?? 78

        NSColor(calibratedRed: 0.11, green: 0.12, blue: 0.14, alpha: 1.0).setFill()
        NSRect(x: 0, y: dirtyRect.minY, width: gutterTotal, height: dirtyRect.height).fill()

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
        let commentsFrame = frames.first { $0.column == .comments }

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
                    if showOpcodes, let opcodesFrame {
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

                    // Operands column (clipped to column width so resizing never bleeds into Comments)
                    if let operandsFrame {
                        let clipRect = NSRect(x: operandsFrame.minX + 8, y: y, width: max(4, operandsFrame.width - 14), height: rowHeight)
                        NSGraphicsContext.saveGraphicsState()
                        clipRect.clip()
                        _ = drawOperands(ins.operandTokens, at: NSPoint(x: operandsFrame.minX + 8, y: y + 2))
                        NSGraphicsContext.restoreGraphicsState()
                    }

                    // Comments / Branch Evaluation column
                    if let commentsFrame {
                        let clipRect = NSRect(x: commentsFrame.minX + 8, y: y, width: max(4, commentsFrame.width - 12), height: rowHeight)
                        NSGraphicsContext.saveGraphicsState()
                        clipRect.clip()

                        var infoX = commentsFrame.minX + 8
                        if let arrow = branchArrows.first(where: { $0.sourceAddress == ins.address && $0.evaluation != .unknown }) {
                            let isTaken = arrow.evaluation == .taken
                            let badge = isTaken ? "✓ TAKEN" : "✗ NOT TAKEN"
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
                        }

                        NSGraphicsContext.restoreGraphicsState()
                    }
                }
            }
        }

        // 2. Draw OllyDbg/x64dbg Jump Arrows in the Flow gutter
        drawJumpArrows(in: dirtyRect, gutterTotal: gutterTotal)
    }

    private func drawJumpArrows(in dirtyRect: NSRect, gutterTotal: CGFloat) {
        let rightEdge = gutterTotal - 5
        guard rightEdge > bpGutterWidth + 4 else { return }
        let laneSpacing: CGFloat = 9.0

        NSGraphicsContext.saveGraphicsState()
        NSRect(x: bpGutterWidth, y: dirtyRect.minY, width: max(0, gutterTotal - bpGutterWidth), height: dirtyRect.height).clip()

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

        NSGraphicsContext.restoreGraphicsState()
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
