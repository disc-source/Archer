import SwiftUI

/// AppKit-backed virtualized 16-byte Hex & ASCII dump view with diff glow and byte selection.
///
/// Pure view: renders a `HexGridViewModel` and reports `HexGridAction`s.
public struct HexGridView: NSViewRepresentable {
    public let model: HexGridViewModel
    public let onAction: (HexGridAction) -> Void

    public init(model: HexGridViewModel, onAction: @escaping (HexGridAction) -> Void) {
        self.model = model
        self.onAction = onAction
    }

    public func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = NSColor(calibratedRed: 0.09, green: 0.10, blue: 0.12, alpha: 1.0)

        let canvas = HexNSView()
        scrollView.documentView = canvas
        return scrollView
    }

    public func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let canvas = scrollView.documentView as? HexNSView else { return }
        canvas.model = model
        canvas.onAction = onAction

        let rowCount = max(1, model.rowCount)
        let width = max(scrollView.contentSize.width, HexGridLayout.minContentWidth)
        let height = max(scrollView.contentSize.height, CGFloat(rowCount) * HexGridLayout.rowHeight + 16)
        canvas.frame = NSRect(x: 0, y: 0, width: width, height: height)
        canvas.needsDisplay = true

        // Bring a newly chosen search match on screen.
        if model.revealTarget?.matchOffset != canvas.revealedMatchOffset {
            canvas.revealedMatchOffset = model.revealTarget?.matchOffset
            if let target = model.revealTarget {
                let rowHeight = HexGridLayout.rowHeight
                let rect = NSRect(x: 0, y: CGFloat(target.firstRow) * rowHeight - rowHeight * 2,
                                  width: 1, height: CGFloat(target.lastRow - target.firstRow + 5) * rowHeight)
                canvas.scrollToVisible(rect)
            }
        }
    }
}

final class HexNSView: NSView {
    var model = HexGridViewModel.empty
    var onAction: ((HexGridAction) -> Void)?
    /// Search match last scrolled into view, so it is scrolled to only once.
    var revealedMatchOffset: Int?

    private var rowHeight: CGFloat { HexGridLayout.rowHeight }
    private var layout: HexGridLayout { HexGridLayout(addressWidth: model.addressWidth) }

    private let monoFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    private let boldMonoFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold)

    override var isFlipped: Bool { true }

    private func searchFill(_ highlight: HexGridViewModel.SearchHighlight) -> NSColor {
        switch highlight {
        case .current: NSColor.systemYellow.withAlphaComponent(0.55)
        case .match: NSColor.systemYellow.withAlphaComponent(0.22)
        case .none: .clear
        }
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        guard let offset = layout.offset(atX: pt.x, y: pt.y, byteCount: model.byteCount) else { return }
        onAction?(.selectByte(offset: offset))
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(calibratedRed: 0.09, green: 0.10, blue: 0.12, alpha: 1.0).setFill()
        dirtyRect.fill()

        if let emptyText = model.emptyText {
            (emptyText as NSString).draw(at: NSPoint(x: 16, y: 12), withAttributes: [
                .font: monoFont,
                .foregroundColor: NSColor(white: 0.5, alpha: 1.0)
            ])
            return
        }

        let layout = self.layout
        let totalRows = model.rowCount
        let startRow = max(0, Int(floor(dirtyRect.minY / rowHeight)))
        let endRow = min(totalRows - 1, Int(ceil(dirtyRect.maxY / rowHeight)))
        guard startRow <= endRow else { return }

        for row in startRow...endRow {
            let y = CGFloat(row) * rowHeight + 4
            let rowModel = model.row(at: row)

            if row % 2 == 1 {
                NSColor(white: 1.0, alpha: 0.025).setFill()
                NSRect(x: 0, y: y - 2, width: bounds.width, height: rowHeight).fill()
            }

            // Address column
            (rowModel.addressText as NSString).draw(
                at: NSPoint(x: 10, y: y),
                withAttributes: [
                    .font: monoFont,
                    .foregroundColor: NSColor(calibratedRed: 0.55, green: 0.68, blue: 0.85, alpha: 0.9)
                ]
            )

            // 16 Hex bytes + ASCII preview
            for (col, cell) in rowModel.bytes.enumerated() {
                let bx = layout.byteX(col: col)
                let isChanged = cell.isChanged
                let isSelected = cell.isSelected
                let search = cell.search

                if isSelected {
                    NSColor.systemBlue.withAlphaComponent(0.30).setFill()
                    NSRect(x: bx - 2, y: y - 1, width: 22, height: rowHeight - 2).fill()
                } else if search != .none {
                    searchFill(search).setFill()
                    NSRect(x: bx - 2, y: y - 1, width: 22, height: rowHeight - 2).fill()
                } else if isChanged {
                    NSColor.systemOrange.withAlphaComponent(0.28).setFill()
                    NSRect(x: bx - 2, y: y - 1, width: 22, height: rowHeight - 2).fill()
                }
                if search != .none {
                    searchFill(search).setFill()
                    NSRect(x: layout.asciiX(col: col) - 0.5, y: y - 1, width: 8.2, height: rowHeight - 2).fill()
                }

                if cell.isUnreadable {
                    (cell.hex as NSString).draw(at: NSPoint(x: bx, y: y), withAttributes: [
                        .font: monoFont,
                        .foregroundColor: NSColor(white: 0.35, alpha: 1.0)
                    ])
                } else {
                    let fg: NSColor = isChanged ? .systemOrange : (cell.isZero ? NSColor(white: 0.42, alpha: 1.0) : NSColor(white: 0.90, alpha: 1.0))
                    (cell.hex as NSString).draw(at: NSPoint(x: bx, y: y), withAttributes: [
                        .font: isChanged ? boldMonoFont : monoFont,
                        .foregroundColor: fg
                    ])

                    (cell.ascii as NSString).draw(at: NSPoint(x: layout.asciiX(col: col), y: y), withAttributes: [
                        .font: monoFont,
                        .foregroundColor: cell.isPrintable
                            ? NSColor(calibratedRed: 0.62, green: 0.84, blue: 0.66, alpha: 1.0)
                            : NSColor(white: 0.35, alpha: 1.0)
                    ])
                }
            }
        }
    }
}
