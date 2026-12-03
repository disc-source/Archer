import SwiftUI
import AppKit
import DebuggerCore

/// AppKit-backed virtualized source code canvas with gutter breakpoints, synced highlight, and inline ghost variable values.
public struct SourceCanvasView: NSViewRepresentable {
    public let filePath: String
    public let lines: [String]
    public let activeLine: Int?
    public let highlightedLine: Int?
    public let breakpointLines: Set<Int>
    public let inlineValues: [Int: String]
    public let onToggleBreakpoint: (Int) -> Void
    public let onSelectLine: (Int) -> Void

    public init(
        filePath: String,
        lines: [String],
        activeLine: Int?,
        highlightedLine: Int?,
        breakpointLines: Set<Int>,
        inlineValues: [Int: String] = [:],
        onToggleBreakpoint: @escaping (Int) -> Void,
        onSelectLine: @escaping (Int) -> Void
    ) {
        self.filePath = filePath
        self.lines = lines
        self.activeLine = activeLine
        self.highlightedLine = highlightedLine
        self.breakpointLines = breakpointLines
        self.inlineValues = inlineValues
        self.onToggleBreakpoint = onToggleBreakpoint
        self.onSelectLine = onSelectLine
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
        canvas.onToggleBreakpoint = onToggleBreakpoint
        canvas.onSelectLine = onSelectLine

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
    let rowHeight: CGFloat = 20.0
    let gutterWidth: CGFloat = 58.0

    var lines: [String] = []
    var activeLine: Int?
    var highlightedLine: Int?
    var breakpointLines: Set<Int> = []
    var inlineValues: [Int: String] = [:]
    var onToggleBreakpoint: ((Int) -> Void)?
    var onSelectLine: ((Int) -> Void)?

    private let codeFont = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
    private let gutterFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    private let ghostFont = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)

    override var isFlipped: Bool { true }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let lineNumber = Int(point.y / rowHeight) + 1
        guard lineNumber >= 1, lineNumber <= lines.count else { return }

        if point.x < gutterWidth {
            onToggleBreakpoint?(lineNumber)
        } else {
            onSelectLine?(lineNumber)
        }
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
            let codePoint = NSPoint(x: gutterWidth + 12, y: y + 2)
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
