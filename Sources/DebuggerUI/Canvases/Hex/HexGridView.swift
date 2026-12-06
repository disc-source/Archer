import SwiftUI
import DebuggerCore

/// AppKit-backed virtualized 16-byte Hex & ASCII dump view with diff glow and byte selection.
///
/// Pure view: renders a `HexGridModel` and reports `HexGridAction`s. The clicked byte
/// selection is view-local UI state.
public struct HexGridView: NSViewRepresentable {
    public let model: HexGridModel
    public let onAction: (HexGridAction) -> Void

    public init(model: HexGridModel, onAction: @escaping (HexGridAction) -> Void) {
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

        let rowCount = max(1, HexGridLayout.rowCount(byteCount: model.chunk?.bytes.count ?? 0))
        let width = max(scrollView.contentSize.width, HexGridLayout.minContentWidth)
        let height = max(scrollView.contentSize.height, CGFloat(rowCount) * HexGridLayout.rowHeight + 16)
        canvas.frame = NSRect(x: 0, y: 0, width: width, height: height)
        canvas.needsDisplay = true

        // Bring a newly chosen search match on screen.
        if model.currentMatchOffset != canvas.revealedMatchOffset {
            canvas.revealedMatchOffset = model.currentMatchOffset
            if let row = model.currentMatchRow {
                let rowHeight = HexGridLayout.rowHeight
                let lastRow = (model.currentMatchOffset! + max(1, model.searchLength) - 1) / HexGridLayout.bytesPerRow
                let rect = NSRect(x: 0, y: CGFloat(row) * rowHeight - rowHeight * 2,
                                  width: 1, height: CGFloat(lastRow - row + 5) * rowHeight)
                canvas.scrollToVisible(rect)
            }
        }
    }
}

final class HexNSView: NSView {
    var model = HexGridModel.empty
    var onAction: ((HexGridAction) -> Void)?
    /// First byte of the clicked 8-byte selection.
    var selectedOffset: Int?
    /// Search match last scrolled into view, so it is scrolled to only once.
    var revealedMatchOffset: Int?

    private var rowHeight: CGFloat { HexGridLayout.rowHeight }
    private var layout: HexGridLayout { HexGridLayout(addressWidth: model.addressWidth) }

    private let monoFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    private let boldMonoFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold)

    override var isFlipped: Bool { true }

    private func searchFill(_ highlight: HexGridModel.SearchHighlight) -> NSColor {
        switch highlight {
        case .current: NSColor.systemYellow.withAlphaComponent(0.55)
        case .match: NSColor.systemYellow.withAlphaComponent(0.22)
        case .none: .clear
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard let chunk = model.chunk else { return }
        let pt = convert(event.locationInWindow, from: nil)
        guard let offset = layout.offset(atX: pt.x, y: pt.y, byteCount: chunk.bytes.count),
              let inspection = HexGridSelection.inspection(of: chunk, at: offset)
        else { return }

        selectedOffset = offset
        needsDisplay = true
        onAction?(.inspect(bytes: inspection.bytes, label: inspection.label))
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(calibratedRed: 0.09, green: 0.10, blue: 0.12, alpha: 1.0).setFill()
        dirtyRect.fill()

        guard let chunk = model.chunk, !chunk.bytes.isEmpty else {
            ("No memory loaded" as NSString).draw(at: NSPoint(x: 16, y: 12), withAttributes: [
                .font: monoFont,
                .foregroundColor: NSColor(white: 0.5, alpha: 1.0)
            ])
            return
        }

        let layout = self.layout
        let bytes = chunk.bytes
        let totalRows = HexGridLayout.rowCount(byteCount: bytes.count)
        let startRow = max(0, Int(floor(dirtyRect.minY / rowHeight)))
        let endRow = min(totalRows - 1, Int(ceil(dirtyRect.maxY / rowHeight)))
        guard startRow <= endRow else { return }

        for row in startRow...endRow {
            let y = CGFloat(row) * rowHeight + 4
            let rowAddr = chunk.address.adding(Int64(row * HexGridLayout.bytesPerRow))

            if row % 2 == 1 {
                NSColor(white: 1.0, alpha: 0.025).setFill()
                NSRect(x: 0, y: y - 2, width: bounds.width, height: rowHeight).fill()
            }

            // Address column
            (rowAddr.formattedHex(width: model.addressWidth, prefix: true) as NSString).draw(
                at: NSPoint(x: 10, y: y),
                withAttributes: [
                    .font: monoFont,
                    .foregroundColor: NSColor(calibratedRed: 0.55, green: 0.68, blue: 0.85, alpha: 0.9)
                ]
            )

            // 16 Hex bytes + ASCII preview
            for col in 0..<HexGridLayout.bytesPerRow {
                let offset = row * HexGridLayout.bytesPerRow + col
                guard offset < bytes.count else { break }

                let bx = layout.byteX(col: col)
                let isChanged = model.changedOffsets.contains(offset)
                let isSelected = HexGridSelection.contains(offset, selectedOffset: selectedOffset)
                let search = model.searchHighlight(at: offset)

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

                if chunk.unreadableOffsets.contains(offset) {
                    ("??" as NSString).draw(at: NSPoint(x: bx, y: y), withAttributes: [
                        .font: monoFont,
                        .foregroundColor: NSColor(white: 0.35, alpha: 1.0)
                    ])
                } else {
                    let b = bytes[bytes.startIndex + offset]
                    let fg: NSColor = isChanged ? .systemOrange : (b == 0 ? NSColor(white: 0.42, alpha: 1.0) : NSColor(white: 0.90, alpha: 1.0))
                    (HexByteCell.hex(b) as NSString).draw(at: NSPoint(x: bx, y: y), withAttributes: [
                        .font: isChanged ? boldMonoFont : monoFont,
                        .foregroundColor: fg
                    ])

                    (HexByteCell.ascii(b) as NSString).draw(at: NSPoint(x: layout.asciiX(col: col), y: y), withAttributes: [
                        .font: monoFont,
                        .foregroundColor: HexByteCell.isPrintable(b)
                            ? NSColor(calibratedRed: 0.62, green: 0.84, blue: 0.66, alpha: 1.0)
                            : NSColor(white: 0.35, alpha: 1.0)
                    ])
                }
            }
        }
    }
}
