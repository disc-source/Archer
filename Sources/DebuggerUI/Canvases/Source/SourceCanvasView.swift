import SwiftUI

/// AppKit-backed virtualized source code canvas with gutter breakpoints, synced highlight,
/// inline ghost values, and variable hover inspection.
///
/// Pure view: renders a `SourceCanvasViewModel` and reports `SourceCanvasAction`s. Hover cards are
/// fetched through `evaluateHover`, an async request/response that the canvas debounces and caches
/// per `hoverContextKey`.
public struct SourceCanvasView: NSViewRepresentable {
    public let model: SourceCanvasViewModel
    public let onAction: (SourceCanvasAction) -> Void
    public let evaluateHover: ((String) async -> SourceHoverCardViewModel?)?

    public init(
        model: SourceCanvasViewModel,
        onAction: @escaping (SourceCanvasAction) -> Void,
        evaluateHover: ((String) async -> SourceHoverCardViewModel?)? = nil
    ) {
        self.model = model
        self.onAction = onAction
        self.evaluateHover = evaluateHover
    }

    public func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = NSColor(calibratedRed: 0.10, green: 0.11, blue: 0.13, alpha: 1.0)

        let canvas = SourceNSView()
        canvas.onAction = onAction
        canvas.evaluateHover = evaluateHover
        scrollView.documentView = canvas
        return scrollView
    }

    public func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let canvas = scrollView.documentView as? SourceNSView else { return }
        let lineChanged = canvas.model.activeLine != model.activeLine
        canvas.update(model: model)
        canvas.onAction = onAction
        canvas.evaluateHover = evaluateHover

        let minWidth = max(scrollView.contentSize.width, canvas.preferredContentWidth)
        let height = max(scrollView.contentSize.height, CGFloat(max(model.document.lines.count, 1)) * canvas.rowHeight + 24)
        canvas.frame = NSRect(x: 0, y: 0, width: minWidth, height: height)
        canvas.needsDisplay = true

        if lineChanged, let line = model.activeLine, line > 0 {
            let targetY = CGFloat(line - 1) * canvas.rowHeight
            let visibleRect = scrollView.documentVisibleRect
            if targetY < visibleRect.minY + 40 || targetY > visibleRect.maxY - 60 {
                canvas.scrollToVisible(NSRect(x: 0, y: max(0, targetY - 120), width: 10, height: 240))
            }
        }
    }
}

/// Draws a `SourceCanvasViewModel`. Local state is limited to pointer hover, the hover card
/// request in flight, cards already fetched for the current stop, and rendered line images.
final class SourceNSView: NSView {
    private struct ActiveHover {
        let target: SourceHoverTarget
        let tokenRect: NSRect
        let card: SourceHoverCardViewModel
    }

    let rowHeight: CGFloat = 20.0
    private(set) var gutterWidth: CGFloat = 58.0
    private(set) var preferredContentWidth: CGFloat = 900.0
    private let codeLeftPadding: CGFloat = 12.0

    private(set) var model = SourceCanvasViewModel.empty
    var onAction: ((SourceCanvasAction) -> Void)?
    var evaluateHover: ((String) async -> SourceHoverCardViewModel?)?

    private var lines: [String] { model.document.lines }

    private var hoveredRow: Int?
    private var hoveredGutterRow: Int?
    private var renderedLines: [Int: NSAttributedString] = [:]
    private var contextMenuEntries: [SourceMenuEntry] = []

    private let codeFont = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
    private let gutterFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    private let ghostFont = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
    private let hoverMonoFont = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
    private let hoverBoldMonoFont = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .semibold)
    private let hoverTypeFont = NSFont.monospacedSystemFont(ofSize: 10.5, weight: .regular)

    private var hoverTrackingArea: NSTrackingArea?
    private var hoverCache: [String: SourceHoverCardViewModel?] = [:]
    private var pendingTarget: SourceHoverTarget?
    private var activeHover: ActiveHover?
    private var hoverTask: Task<Void, Never>?

    override var isFlipped: Bool { true }

    func update(model newModel: SourceCanvasViewModel) {
        let old = model
        model = newModel

        if newModel.document != old.document {
            renderedLines.removeAll(keepingCapacity: true)

            // Scale gutter dynamically for 4+/5+ digit source files so line numbers never collide with PC arrow
            let digits = SourceCanvasLayout.gutterDigitCount(lineCount: lines.count)
            let digitWidth = ("8" as NSString).size(withAttributes: [.font: gutterFont]).width
            gutterWidth = ceil(22 + CGFloat(digits) * digitWidth + 16)

            // Compute horizontal scroll width from the longest line (capped reasonably for huge minified files)
            let maxChars = SourceCanvasLayout.maxLineLength(lines)
            let charWidth = ("M" as NSString).size(withAttributes: [.font: codeFont]).width
            preferredContentWidth = max(900, gutterWidth + codeLeftPadding + CGFloat(maxChars) * charWidth + 240)
        }

        if newModel.hoverContextKey != old.hoverContextKey {
            hoverCache.removeAll()
            clearHover()
        }
        if !newModel.isHoverEnabled {
            clearHover()
        }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil {
            clearHover()
        }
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
        let point = convert(event.locationInWindow, from: nil)
        let validRow = SourceCanvasLayout.row(atY: point.y, rowHeight: rowHeight, lineCount: lines.count)
        let newGutterRow = (validRow != nil && point.x < gutterWidth) ? validRow : nil

        if hoveredRow != validRow || hoveredGutterRow != newGutterRow {
            hoveredRow = validRow
            hoveredGutterRow = newGutterRow
            needsDisplay = true
        }

        guard model.isHoverEnabled, evaluateHover != nil else {
            clearHover()
            return
        }

        let codeOriginX = gutterWidth + codeLeftPadding
        guard let row = validRow, point.x >= codeOriginX else {
            clearHover()
            return
        }

        let line = lines[row]
        guard let utf16Offset = utf16Offset(in: line, atX: point.x - codeOriginX),
              let target = model.document.hoverTarget(atRow: row, utf16Offset: utf16Offset)
        else {
            clearHover()
            return
        }

        if activeHover?.target == target || pendingTarget == target {
            return
        }

        hoverTask?.cancel()
        hoverTask = nil
        pendingTarget = target

        let rect = tokenRect(for: target.range, in: line, row: row)

        // Reuse the card fetched for the current stop/frame immediately.
        if let cached = hoverCache[target.expression] {
            pendingTarget = nil
            if let card = cached {
                activeHover = ActiveHover(target: target, tokenRect: rect, card: card)
            } else {
                activeHover = nil
            }
            needsDisplay = true
            return
        }

        let capturedContextKey = model.hoverContextKey
        let evaluator = evaluateHover
        hoverTask = Task { @MainActor [weak self] in
            // Debounce fast cursor sweeps across code.
            try? await Task.sleep(nanoseconds: 160_000_000)
            guard let self, !Task.isCancelled else { return }
            guard self.model.isHoverEnabled,
                  self.model.hoverContextKey == capturedContextKey,
                  self.pendingTarget == target,
                  let evaluator
            else { return }

            let card = await evaluator(target.expression)
            guard !Task.isCancelled, self.model.hoverContextKey == capturedContextKey else { return }

            self.hoverCache[target.expression] = card
            guard self.pendingTarget == target else { return }
            self.pendingTarget = nil

            if let card {
                self.activeHover = ActiveHover(target: target, tokenRect: rect, card: card)
            } else {
                self.activeHover = nil
            }
            self.needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        if hoveredRow != nil || hoveredGutterRow != nil {
            hoveredRow = nil
            hoveredGutterRow = nil
            needsDisplay = true
        }
        clearHover()
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        guard let row = SourceCanvasLayout.row(atY: point.y, rowHeight: rowHeight, lineCount: lines.count) else {
            return nil
        }

        let codeOriginX = gutterWidth + codeLeftPadding
        let target = point.x >= codeOriginX
            ? utf16Offset(in: lines[row], atX: point.x - codeOriginX).flatMap { model.document.hoverTarget(atRow: row, utf16Offset: $0) }
            : nil

        contextMenuEntries = model.contextMenu(line: row + 1, target: target)
        let menu = NSMenu(title: "Source")
        for (index, entry) in contextMenuEntries.enumerated() {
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

    private func clearHover() {
        hoverTask?.cancel()
        hoverTask = nil
        pendingTarget = nil
        if activeHover != nil {
            activeHover = nil
            needsDisplay = true
        }
    }

    override func mouseDown(with event: NSEvent) {
        clearHover()
        let point = convert(event.locationInWindow, from: nil)
        guard let row = SourceCanvasLayout.row(atY: point.y, rowHeight: rowHeight, lineCount: lines.count) else { return }
        let lineNumber = row + 1

        if point.x < gutterWidth {
            onAction?(.toggleBreakpoint(line: lineNumber))
        } else {
            onAction?(.selectLine(line: lineNumber))
        }
    }

    private func measurePrefixWidth(_ nsLine: NSString, length: Int) -> CGFloat {
        guard length > 0 else { return 0 }
        let prefix = nsLine.substring(to: min(length, nsLine.length)) as NSString
        return prefix.size(withAttributes: [.font: codeFont]).width
    }

    private func utf16Offset(in line: String, atX relX: CGFloat) -> Int? {
        let nsLine = line as NSString
        let len = nsLine.length
        guard len > 0, relX >= 0 else { return nil }
        let totalWidth = measurePrefixWidth(nsLine, length: len)
        guard relX < totalWidth else { return nil }

        var lo = 0
        var hi = len - 1
        while lo < hi {
            let mid = (lo + hi) / 2
            let w = measurePrefixWidth(nsLine, length: mid + 1)
            if relX < w {
                hi = mid
            } else {
                lo = mid + 1
            }
        }
        return lo
    }

    private func tokenRect(for range: NSRange, in line: String, row: Int) -> NSRect {
        let nsLine = line as NSString
        let startX = gutterWidth + codeLeftPadding + measurePrefixWidth(nsLine, length: range.location)
        let endX = gutterWidth + codeLeftPadding + measurePrefixWidth(nsLine, length: range.location + range.length)
        let y = CGFloat(row) * rowHeight
        return NSRect(x: startX, y: y + 1, width: max(6, endX - startX), height: rowHeight - 2)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(calibratedRed: 0.10, green: 0.11, blue: 0.13, alpha: 1.0).setFill()
        dirtyRect.fill()

        // Gutter background
        let gutterRect = NSRect(x: 0, y: dirtyRect.minY, width: gutterWidth, height: dirtyRect.height)
        NSColor(calibratedRed: 0.13, green: 0.14, blue: 0.16, alpha: 1.0).setFill()
        gutterRect.fill()

        NSColor(white: 1.0, alpha: 0.08).setStroke()
        let sep = NSBezierPath()
        sep.move(to: NSPoint(x: gutterWidth, y: dirtyRect.minY))
        sep.line(to: NSPoint(x: gutterWidth, y: dirtyRect.maxY))
        sep.stroke()

        guard !lines.isEmpty else { return }
        let startRow = max(0, Int(floor(dirtyRect.minY / rowHeight)))
        let endRow = min(lines.count - 1, Int(ceil(dirtyRect.maxY / rowHeight)))
        guard startRow <= endRow else { return }

        for row in startRow...endRow {
            let lineNum = row + 1
            let y = CGFloat(row) * rowHeight
            let rowRect = NSRect(x: gutterWidth, y: y, width: bounds.width - gutterWidth, height: rowHeight)

            // Active PC / highlighted / hovered line tint
            if lineNum == model.activeLine {
                NSColor(calibratedRed: 0.16, green: 0.34, blue: 0.56, alpha: 0.45).setFill()
                rowRect.fill()
            } else if lineNum == model.highlightedLine {
                NSColor(calibratedRed: 0.90, green: 0.72, blue: 0.25, alpha: 0.16).setFill()
                rowRect.fill()
            } else if hoveredRow == row {
                NSColor(white: 1.0, alpha: 0.035).setFill()
                rowRect.fill()
            }

            // Subtle highlight behind the hovered variable token
            if let hover = activeHover, hover.target.row == row {
                let hlPath = NSBezierPath(roundedRect: hover.tokenRect, xRadius: 3, yRadius: 3)
                NSColor(calibratedRed: 0.32, green: 0.66, blue: 0.96, alpha: 0.22).setFill()
                hlPath.fill()

                let underline = NSBezierPath()
                underline.move(to: NSPoint(x: hover.tokenRect.minX, y: hover.tokenRect.maxY - 0.5))
                underline.line(to: NSPoint(x: hover.tokenRect.maxX, y: hover.tokenRect.maxY - 0.5))
                underline.lineWidth = 1.0
                NSColor(calibratedRed: 0.48, green: 0.78, blue: 1.0, alpha: 0.85).setStroke()
                underline.stroke()
            }

            // Breakpoint dot (or faint ghost dot when hovering gutter)
            let dotRect = NSRect(x: 8, y: y + 5, width: 10, height: 10)
            if model.breakpointLines.contains(lineNum) {
                NSColor.systemRed.setFill()
                NSBezierPath(ovalIn: dotRect).fill()
            } else if hoveredGutterRow == row {
                NSColor.systemRed.withAlphaComponent(0.32).setFill()
                NSBezierPath(ovalIn: dotRect).fill()
            }

            // Active PC arrow in gutter
            if lineNum == model.activeLine {
                let arrow = NSBezierPath()
                arrow.move(to: NSPoint(x: gutterWidth - 11, y: y + 5))
                arrow.line(to: NSPoint(x: gutterWidth - 3, y: y + rowHeight / 2))
                arrow.line(to: NSPoint(x: gutterWidth - 11, y: y + rowHeight - 5))
                arrow.close()
                NSColor.systemYellow.setFill()
                arrow.fill()
            }

            // Right-aligned line number (scales cleanly for 4+/5+ digit files)
            let numStr = "\(lineNum)" as NSString
            let numAttrs: [NSAttributedString.Key: Any] = [
                .font: gutterFont,
                .foregroundColor: lineNum == model.activeLine ? NSColor.white : NSColor(white: 0.55, alpha: 1.0)
            ]
            let numWidth = numStr.size(withAttributes: numAttrs).width
            let numX = max(20, gutterWidth - 15 - numWidth)
            numStr.draw(at: NSPoint(x: numX, y: y + 3), withAttributes: numAttrs)

            // Cached single-pass syntax-highlighted code line
            let attributed = renderedLine(at: row)
            let codePoint = NSPoint(x: gutterWidth + codeLeftPadding, y: y + 2)
            attributed.draw(at: codePoint)

            // Inline ghost variable annotation (JetBrains-style)
            if let ghost = model.inlineAnnotations[lineNum] {
                let textWidth = attributed.size().width
                let ghostAttr: [NSAttributedString.Key: Any] = [
                    .font: ghostFont,
                    .foregroundColor: NSColor(calibratedRed: 0.52, green: 0.78, blue: 0.68, alpha: 0.85)
                ]
                (ghost as NSString).draw(at: NSPoint(x: codePoint.x + textWidth + 16, y: y + 3), withAttributes: ghostAttr)
            }
        }

        // Draw floating hover value card on top of all source rows
        if let hover = activeHover {
            drawHoverBubble(for: hover)
        }
    }

    private func drawHoverBubble(for hover: ActiveHover) {
        let card = hover.card
        let content = NSMutableAttributedString()
        content.append(NSAttributedString(string: card.expression, attributes: [
            .font: hoverBoldMonoFont,
            .foregroundColor: NSColor(calibratedRed: 0.46, green: 0.82, blue: 0.98, alpha: 1.0)
        ]))
        content.append(NSAttributedString(string: " = ", attributes: [
            .font: hoverMonoFont,
            .foregroundColor: NSColor(white: 0.60, alpha: 1.0)
        ]))
        content.append(NSAttributedString(string: card.value, attributes: [
            .font: hoverMonoFont,
            .foregroundColor: NSColor(calibratedRed: 0.56, green: 0.88, blue: 0.62, alpha: 1.0)
        ]))

        if let deref = card.dereferenced {
            content.append(NSAttributedString(string: "\n*\(card.expression)", attributes: [
                .font: hoverBoldMonoFont,
                .foregroundColor: NSColor(calibratedRed: 0.98, green: 0.78, blue: 0.42, alpha: 1.0)
            ]))
            content.append(NSAttributedString(string: " = ", attributes: [
                .font: hoverMonoFont,
                .foregroundColor: NSColor(white: 0.60, alpha: 1.0)
            ]))
            content.append(NSAttributedString(string: deref, attributes: [
                .font: hoverMonoFont,
                .foregroundColor: NSColor(calibratedRed: 0.96, green: 0.88, blue: 0.64, alpha: 1.0)
            ]))
        }

        if let addr = card.address {
            content.append(NSAttributedString(string: "\n&\(card.expression)", attributes: [
                .font: hoverTypeFont,
                .foregroundColor: NSColor(white: 0.62, alpha: 1.0)
            ]))
            content.append(NSAttributedString(string: " = \(addr)", attributes: [
                .font: hoverTypeFont,
                .foregroundColor: NSColor(calibratedRed: 0.84, green: 0.68, blue: 0.98, alpha: 1.0)
            ]))
        }

        if let typeName = card.typeName {
            content.append(NSAttributedString(string: "\n\(typeName)", attributes: [
                .font: hoverTypeFont,
                .foregroundColor: NSColor(white: 0.58, alpha: 1.0)
            ]))
        }

        let vis = visibleRect
        let padH: CGFloat = 10
        let padV: CGFloat = 7
        let maxBubbleWidth = min(460, max(180, vis.width - 24))
        let maxTextWidth = maxBubbleWidth - padH * 2

        let textBounds = content.boundingRect(
            with: NSSize(width: maxTextWidth, height: 160),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        let bubbleW = ceil(min(maxTextWidth, textBounds.width)) + padH * 2
        let bubbleH = ceil(min(160, textBounds.height)) + padV * 2

        // Prefer below the hovered token; flip above if near the bottom of the visible viewport.
        var bubbleX = hover.tokenRect.minX
        if bubbleX + bubbleW > vis.maxX - 8 {
            bubbleX = vis.maxX - bubbleW - 8
        }
        bubbleX = max(vis.minX + 8, bubbleX)

        var bubbleY = hover.tokenRect.maxY + 4
        if bubbleY + bubbleH > vis.maxY - 8 {
            let aboveY = hover.tokenRect.minY - bubbleH - 4
            if aboveY >= vis.minY + 4 {
                bubbleY = aboveY
            }
        }

        let bubbleRect = NSRect(x: bubbleX, y: bubbleY, width: bubbleW, height: bubbleH)

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.55)
        shadow.shadowBlurRadius = 10
        shadow.shadowOffset = NSSize(width: 0, height: -2)
        shadow.set()

        let bgPath = NSBezierPath(roundedRect: bubbleRect, xRadius: 6, yRadius: 6)
        NSColor(calibratedRed: 0.14, green: 0.16, blue: 0.20, alpha: 0.97).setFill()
        bgPath.fill()
        NSGraphicsContext.restoreGraphicsState()

        NSColor(white: 1.0, alpha: 0.22).setStroke()
        bgPath.lineWidth = 1.0
        bgPath.stroke()

        let textRect = NSRect(
            x: bubbleRect.minX + padH,
            y: bubbleRect.minY + padV,
            width: bubbleRect.width - padH * 2,
            height: bubbleRect.height - padV * 2
        )
        content.draw(with: textRect, options: [.usesLineFragmentOrigin, .usesFontLeading])
    }

    private func renderedLine(at row: Int) -> NSAttributedString {
        if let cached = renderedLines[row] {
            return cached
        }
        let rendered = NSMutableAttributedString(
            string: lines[row],
            attributes: [
                .font: codeFont,
                .foregroundColor: Self.color(for: .plain)
            ]
        )
        for span in model.document.spans(atRow: row) {
            rendered.addAttribute(.foregroundColor, value: Self.color(for: span.style), range: span.range)
        }
        renderedLines[row] = rendered
        return rendered
    }

    private static func color(for style: SourceTokenStyle) -> NSColor {
        switch style {
        case .plain:        return NSColor(white: 0.90, alpha: 1.0)
        case .keyword:      return NSColor(calibratedRed: 0.96, green: 0.50, blue: 0.62, alpha: 1.0)
        case .type:         return NSColor(calibratedRed: 0.44, green: 0.80, blue: 0.90, alpha: 1.0)
        case .string:       return NSColor(calibratedRed: 0.60, green: 0.86, blue: 0.56, alpha: 1.0)
        case .number:       return NSColor(calibratedRed: 0.94, green: 0.76, blue: 0.46, alpha: 1.0)
        case .comment:      return NSColor(calibratedRed: 0.48, green: 0.58, blue: 0.52, alpha: 1.0)
        case .preprocessor: return NSColor(calibratedRed: 0.82, green: 0.58, blue: 0.92, alpha: 1.0)
        case .attribute:    return NSColor(calibratedRed: 0.86, green: 0.68, blue: 0.96, alpha: 1.0)
        case .functionCall: return NSColor(calibratedRed: 0.56, green: 0.78, blue: 0.98, alpha: 1.0)
        }
    }
}
