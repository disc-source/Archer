import SwiftUI
import DebuggerCore

// MARK: - Sticky Resizable Column Header View

final class DisassemblyHeaderNSView: NSView {
    let columnLayout: DisassemblyColumnLayout
    var visibleColumns: Set<DisassemblyColumn> = DisassemblyColumn.defaultVisible
    var horizontalScrollOffset: CGFloat = 0
    /// Local width changes (resize, reset widths) that only need a relayout.
    var onColumnsChanged: (() -> Void)?
    /// Rows of the show/hide columns menu, from the view model.
    var columnMenu: [DisassemblyColumnMenuItem] = []
    var onAction: ((DisassemblyAction) -> Void)?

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

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu(title: "Disassembly Columns")
        menu.autoenablesItems = false

        for entry in columnMenu {
            let item = NSMenuItem(
                title: entry.column.title,
                action: #selector(handleToggleColumnMenuItem(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = entry.column.rawValue
            item.state = entry.isVisible ? .on : .off
            item.isEnabled = entry.isEnabled
            menu.addItem(item)
        }

        menu.addItem(.separator())

        let resetWidthsItem = NSMenuItem(
            title: "Reset Column Widths",
            action: #selector(handleResetWidthsMenuItem(_:)),
            keyEquivalent: ""
        )
        resetWidthsItem.target = self
        menu.addItem(resetWidthsItem)

        let resetColumnsItem = NSMenuItem(
            title: "Reset Default Columns",
            action: #selector(handleResetColumnsMenuItem(_:)),
            keyEquivalent: ""
        )
        resetColumnsItem.target = self
        menu.addItem(resetColumnsItem)

        return menu
    }

    @objc private func handleToggleColumnMenuItem(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let col = DisassemblyColumn(rawValue: raw) else { return }
        onAction?(.toggleColumn(col))
    }

    @objc private func handleResetWidthsMenuItem(_ sender: NSMenuItem) {
        columnLayout.resetAllWidths()
        onColumnsChanged?()
    }

    @objc private func handleResetColumnsMenuItem(_ sender: NSMenuItem) {
        onAction?(.resetColumns)
    }

    private func dividerColumn(at viewX: CGFloat) -> DisassemblyColumn? {
        let contentX = viewX + horizontalScrollOffset
        let frames = columnLayout.columnFrames(visibleColumns: visibleColumns)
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
        // dirtyRect may extend beyond bounds when clipsToBounds is false (macOS 14+).
        let dirtyRect = bounds.intersection(dirtyRect)
        NSColor(calibratedRed: 0.14, green: 0.15, blue: 0.19, alpha: 1.0).setFill()
        dirtyRect.fill()

        let frames = columnLayout.columnFrames(visibleColumns: visibleColumns)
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
