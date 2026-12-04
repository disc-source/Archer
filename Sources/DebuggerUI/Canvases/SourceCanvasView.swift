import SwiftUI
import AppKit
import DebuggerCore

/// AppKit-backed virtualized source code canvas with gutter breakpoints, synced highlight, inline ghost values, and variable hover inspection.
public struct SourceCanvasView: NSViewRepresentable {
    public let filePath: String
    public let lines: [String]
    public let activeLine: Int?
    public let highlightedLine: Int?
    public let breakpointLines: Set<Int>
    public let inlineValues: [Int: String]
    public let isHoverEnabled: Bool
    public let hoverContextKey: String
    public let onToggleBreakpoint: (Int) -> Void
    public let onSelectLine: (Int) -> Void
    public let onEvaluateHover: ((String) async -> EvalResult?)?

    public init(
        filePath: String,
        lines: [String],
        activeLine: Int?,
        highlightedLine: Int?,
        breakpointLines: Set<Int>,
        inlineValues: [Int: String] = [:],
        isHoverEnabled: Bool = false,
        hoverContextKey: String = "",
        onToggleBreakpoint: @escaping (Int) -> Void,
        onSelectLine: @escaping (Int) -> Void,
        onEvaluateHover: ((String) async -> EvalResult?)? = nil
    ) {
        self.filePath = filePath
        self.lines = lines
        self.activeLine = activeLine
        self.highlightedLine = highlightedLine
        self.breakpointLines = breakpointLines
        self.inlineValues = inlineValues
        self.isHoverEnabled = isHoverEnabled
        self.hoverContextKey = hoverContextKey
        self.onToggleBreakpoint = onToggleBreakpoint
        self.onSelectLine = onSelectLine
        self.onEvaluateHover = onEvaluateHover
    }

    public func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = NSColor(calibratedRed: 0.10, green: 0.11, blue: 0.13, alpha: 1.0)

        let canvas = SourceNSView()
        canvas.onToggleBreakpoint = onToggleBreakpoint
        canvas.onSelectLine = onSelectLine
        canvas.onEvaluateHover = onEvaluateHover
        scrollView.documentView = canvas
        return scrollView
    }

    public func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let canvas = scrollView.documentView as? SourceNSView else { return }
        let lineChanged = canvas.activeLine != activeLine
        canvas.lines = lines
        canvas.activeLine = activeLine
        canvas.highlightedLine = highlightedLine
        canvas.breakpointLines = breakpointLines
        canvas.inlineValues = inlineValues
        canvas.isHoverEnabled = isHoverEnabled
        canvas.updateHoverContextKey(hoverContextKey)
        canvas.onToggleBreakpoint = onToggleBreakpoint
        canvas.onSelectLine = onSelectLine
        canvas.onEvaluateHover = onEvaluateHover

        let minWidth = max(scrollView.contentSize.width, 900)
        let height = max(scrollView.contentSize.height, CGFloat(max(lines.count, 1)) * canvas.rowHeight + 24)
        canvas.frame = NSRect(x: 0, y: 0, width: minWidth, height: height)
        canvas.needsDisplay = true

        if lineChanged, let line = activeLine, line > 0 {
            let targetY = CGFloat(line - 1) * canvas.rowHeight
            let visibleRect = scrollView.documentVisibleRect
            if targetY < visibleRect.minY + 40 || targetY > visibleRect.maxY - 60 {
                canvas.scrollToVisible(NSRect(x: 0, y: max(0, targetY - 120), width: 10, height: 240))
            }
        }
    }
}

final class SourceNSView: NSView {
    private struct HoverTarget: Equatable {
        let row: Int
        let range: NSRange
        let expression: String
    }

    private struct ActiveHover {
        let target: HoverTarget
        let tokenRect: NSRect
        let result: EvalResult
    }

    let rowHeight: CGFloat = 20.0
    let gutterWidth: CGFloat = 58.0
    private let codeLeftPadding: CGFloat = 12.0

    var lines: [String] = []
    var activeLine: Int?
    var highlightedLine: Int?
    var breakpointLines: Set<Int> = []
    var inlineValues: [Int: String] = [:]
    var isHoverEnabled: Bool = false {
        didSet {
            if !isHoverEnabled {
                clearHover()
            }
        }
    }
    var onToggleBreakpoint: ((Int) -> Void)?
    var onSelectLine: ((Int) -> Void)?
    var onEvaluateHover: ((String) async -> EvalResult?)?

    private let codeFont = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
    private let gutterFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    private let ghostFont = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
    private let hoverMonoFont = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
    private let hoverBoldMonoFont = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .semibold)
    private let hoverTypeFont = NSFont.monospacedSystemFont(ofSize: 10.5, weight: .regular)

    private var hoverTrackingArea: NSTrackingArea?
    private var hoverContextKey: String = ""
    private var hoverCache: [String: EvalResult?] = [:]
    private var pendingTarget: HoverTarget?
    private var activeHover: ActiveHover?
    private var hoverTask: Task<Void, Never>?

    override var isFlipped: Bool { true }

    func updateHoverContextKey(_ newKey: String) {
        guard newKey != hoverContextKey else { return }
        hoverContextKey = newKey
        hoverCache.removeAll()
        clearHover()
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
        guard isHoverEnabled, onEvaluateHover != nil else {
            clearHover()
            return
        }

        let point = convert(event.locationInWindow, from: nil)
        let codeOriginX = gutterWidth + codeLeftPadding
        let row = Int(point.y / rowHeight)
        guard point.x >= codeOriginX, row >= 0, row < lines.count else {
            clearHover()
            return
        }

        let line = lines[row]
        guard let utf16Offset = utf16Offset(in: line, atX: point.x - codeOriginX),
              let match = SourceHoverExpression.match(in: line, atUTF16Offset: utf16Offset)
        else {
            clearHover()
            return
        }

        let target = HoverTarget(row: row, range: match.range, expression: match.expression)
        if activeHover?.target == target || pendingTarget == target {
            return
        }

        hoverTask?.cancel()
        hoverTask = nil
        pendingTarget = target

        let rect = tokenRect(for: match.range, in: line, row: row)

        // Reuse cached value for the current stop/frame immediately.
        if let cached = hoverCache[match.expression] {
            pendingTarget = nil
            if let result = cached {
                activeHover = ActiveHover(target: target, tokenRect: rect, result: result)
            } else {
                activeHover = nil
            }
            needsDisplay = true
            return
        }

        let capturedContextKey = hoverContextKey
        let evaluator = onEvaluateHover
        hoverTask = Task { @MainActor [weak self] in
            // Debounce fast cursor sweeps across code.
            try? await Task.sleep(nanoseconds: 160_000_000)
            guard let self, !Task.isCancelled else { return }
            guard self.isHoverEnabled,
                  self.hoverContextKey == capturedContextKey,
                  self.pendingTarget == target,
                  let evaluator
            else { return }

            let result = await evaluator(target.expression)
            guard !Task.isCancelled, self.hoverContextKey == capturedContextKey else { return }

            self.hoverCache[target.expression] = result
            guard self.pendingTarget == target else { return }
            self.pendingTarget = nil

            if let result {
                self.activeHover = ActiveHover(target: target, tokenRect: rect, result: result)
            } else {
                self.activeHover = nil
            }
            self.needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        clearHover()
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
        let lineNumber = Int(point.y / rowHeight) + 1
        guard lineNumber >= 1, lineNumber <= lines.count else { return }

        if point.x < gutterWidth {
            onToggleBreakpoint?(lineNumber)
        } else {
            onSelectLine?(lineNumber)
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

            // Active PC line highlight
            if lineNum == activeLine {
                NSColor(calibratedRed: 0.16, green: 0.34, blue: 0.56, alpha: 0.45).setFill()
                rowRect.fill()
            } else if lineNum == highlightedLine {
                NSColor(calibratedRed: 0.90, green: 0.72, blue: 0.25, alpha: 0.16).setFill()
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

            // Breakpoint dot
            if breakpointLines.contains(lineNum) {
                let dotRect = NSRect(x: 8, y: y + 5, width: 10, height: 10)
                NSColor.systemRed.setFill()
                NSBezierPath(ovalIn: dotRect).fill()
            }

            // Active PC arrow in gutter
            if lineNum == activeLine {
                let arrow = NSBezierPath()
                arrow.move(to: NSPoint(x: gutterWidth - 11, y: y + 5))
                arrow.line(to: NSPoint(x: gutterWidth - 3, y: y + rowHeight / 2))
                arrow.line(to: NSPoint(x: gutterWidth - 11, y: y + rowHeight - 5))
                arrow.close()
                NSColor.systemYellow.setFill()
                arrow.fill()
            }

            // Line number
            let numStr = String(format: "%3d", lineNum) as NSString
            let numAttrs: [NSAttributedString.Key: Any] = [
                .font: gutterFont,
                .foregroundColor: lineNum == activeLine ? NSColor.white : NSColor(white: 0.55, alpha: 1.0)
            ]
            numStr.draw(at: NSPoint(x: 20, y: y + 3), withAttributes: numAttrs)

            // Syntax-highlighted code line
            let attributed = highlightCLine(lines[row])
            let codePoint = NSPoint(x: gutterWidth + codeLeftPadding, y: y + 2)
            attributed.draw(at: codePoint)

            // Inline ghost variable annotation (JetBrains-style)
            if let ghost = inlineValues[lineNum] {
                let textWidth = attributed.size().width
                let ghostAttr: [NSAttributedString.Key: Any] = [
                    .font: ghostFont,
                    .foregroundColor: NSColor(calibratedRed: 0.52, green: 0.78, blue: 0.68, alpha: 0.85)
                ]
                ("   // " + ghost as NSString).draw(at: NSPoint(x: codePoint.x + textWidth + 16, y: y + 3), withAttributes: ghostAttr)
            }
        }

        // Draw floating hover value card on top of all source rows
        if let hover = activeHover {
            drawHoverBubble(for: hover)
        }
    }

    private func drawHoverBubble(for hover: ActiveHover) {
        let content = NSMutableAttributedString()
        content.append(NSAttributedString(string: hover.result.expression, attributes: [
            .font: hoverBoldMonoFont,
            .foregroundColor: NSColor(calibratedRed: 0.46, green: 0.82, blue: 0.98, alpha: 1.0)
        ]))
        content.append(NSAttributedString(string: " = ", attributes: [
            .font: hoverMonoFont,
            .foregroundColor: NSColor(white: 0.60, alpha: 1.0)
        ]))

        let displayValue: String
        if hover.result.value.count > 240 {
            displayValue = String(hover.result.value.prefix(240)) + "…"
        } else {
            displayValue = hover.result.value
        }
        content.append(NSAttributedString(string: displayValue, attributes: [
            .font: hoverMonoFont,
            .foregroundColor: NSColor(calibratedRed: 0.56, green: 0.88, blue: 0.62, alpha: 1.0)
        ]))

        if let deref = hover.result.dereferencedValue, !deref.isEmpty {
            let trimmedDeref = deref.count > 240 ? String(deref.prefix(240)) + "…" : deref
            content.append(NSAttributedString(string: "\n*\(hover.result.expression)", attributes: [
                .font: hoverBoldMonoFont,
                .foregroundColor: NSColor(calibratedRed: 0.98, green: 0.78, blue: 0.42, alpha: 1.0)
            ]))
            content.append(NSAttributedString(string: " = ", attributes: [
                .font: hoverMonoFont,
                .foregroundColor: NSColor(white: 0.60, alpha: 1.0)
            ]))
            content.append(NSAttributedString(string: trimmedDeref, attributes: [
                .font: hoverMonoFont,
                .foregroundColor: NSColor(calibratedRed: 0.96, green: 0.88, blue: 0.64, alpha: 1.0)
            ]))
        }

        if let addr = hover.result.address, !addr.isEmpty {
            content.append(NSAttributedString(string: "\n&\(hover.result.expression)", attributes: [
                .font: hoverTypeFont,
                .foregroundColor: NSColor(white: 0.62, alpha: 1.0)
            ]))
            content.append(NSAttributedString(string: " = \(addr)", attributes: [
                .font: hoverTypeFont,
                .foregroundColor: NSColor(calibratedRed: 0.84, green: 0.68, blue: 0.98, alpha: 1.0)
            ]))
        }

        if let typeName = hover.result.typeName, !typeName.isEmpty {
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

    private func highlightCLine(_ line: String) -> NSAttributedString {
        let result = NSMutableAttributedString(
            string: line,
            attributes: [
                .font: codeFont,
                .foregroundColor: NSColor(white: 0.90, alpha: 1.0)
            ]
        )

        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("//") {
            result.addAttribute(.foregroundColor, value: NSColor(calibratedRed: 0.48, green: 0.56, blue: 0.52, alpha: 1.0), range: NSRange(location: 0, length: (line as NSString).length))
            return result
        }
        if trimmed.hasPrefix("#") {
            result.addAttribute(.foregroundColor, value: NSColor(calibratedRed: 0.82, green: 0.58, blue: 0.92, alpha: 1.0), range: NSRange(location: 0, length: (line as NSString).length))
            return result
        }

        let keywords = ["void", "int", "uint64_t", "uint32_t", "if", "else", "while", "for", "return", "struct", "const", "volatile", "asm", "static"]
        let ns = line as NSString
        for kw in keywords {
            var searchRange = NSRange(location: 0, length: ns.length)
            while searchRange.location < ns.length {
                let found = ns.range(of: "\\b\(kw)\\b", options: .regularExpression, range: searchRange)
                if found.location == NSNotFound { break }
                result.addAttribute(.foregroundColor, value: NSColor(calibratedRed: 0.96, green: 0.52, blue: 0.62, alpha: 1.0), range: found)
                searchRange.location = found.location + found.length
                searchRange.length = ns.length - searchRange.location
            }
        }
        return result
    }
}
