import SwiftUI
import AppKit
import DebuggerCore

/// AppKit-backed virtualized 16-byte Hex & ASCII dump view with diff glow and byte selection.
public struct HexGridView: NSViewRepresentable {
    public let chunk: MemoryChunk?
    public let changedOffsets: Set<Int>
    public let addressWidth: Int
    public let onSelectBytes: (Data, String) -> Void

    public init(
        chunk: MemoryChunk?,
        changedOffsets: Set<Int>,
        addressWidth: Int = 16,
        onSelectBytes: @escaping (Data, String) -> Void
    ) {
        self.chunk = chunk
        self.changedOffsets = changedOffsets
        self.addressWidth = addressWidth
        self.onSelectBytes = onSelectBytes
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
        canvas.chunk = chunk
        canvas.changedOffsets = changedOffsets
        canvas.addressWidth = addressWidth
        canvas.onSelectBytes = onSelectBytes

        let rowCount = max(1, ((chunk?.bytes.count ?? 0) + 15) / 16)
        let width = max(scrollView.contentSize.width, 720)
        let height = max(scrollView.contentSize.height, CGFloat(rowCount) * canvas.rowHeight + 16)
        canvas.frame = NSRect(x: 0, y: 0, width: width, height: height)
        canvas.needsDisplay = true
    }
}

final class HexNSView: NSView {
    let rowHeight: CGFloat = 19.0
    var chunk: MemoryChunk?
    var changedOffsets: Set<Int> = []
    var addressWidth: Int = 16
    var selectedOffset: Int?
    var onSelectBytes: ((Data, String) -> Void)?

    private let monoFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    private let boldMonoFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold)

    override var isFlipped: Bool { true }

    private var hexStartX: CGFloat {
        CGFloat(addressWidth + 4) * 7.5 + 12
    }

    private func byteX(col: Int) -> CGFloat {
        let gap: CGFloat = col >= 8 ? 10 : 0
        return hexStartX + CGFloat(col) * 24.0 + gap
    }

    override func mouseDown(with event: NSEvent) {
        guard let chunk else { return }
        let pt = convert(event.locationInWindow, from: nil)
        let row = Int(pt.y / rowHeight)
        guard row >= 0 else { return }

        var chosenCol = 0
        for col in 0..<16 {
            let x = byteX(col: col)
            if pt.x >= x - 2 && pt.x <= x + 22 {
                chosenCol = col
                break
            }
        }

        let offset = row * 16 + chosenCol
        guard offset >= 0, offset < chunk.bytes.count else { return }
        selectedOffset = offset
        needsDisplay = true

        let sliceLen = min(8, chunk.bytes.count - offset)
        let slice = chunk.bytes.subdata(in: offset..<(offset + sliceLen))
        let addr = chunk.address.adding(Int64(offset))
        onSelectBytes?(slice, addr.shortHex)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(calibratedRed: 0.09, green: 0.10, blue: 0.12, alpha: 1.0).setFill()
        dirtyRect.fill()

        guard let chunk, !chunk.bytes.isEmpty else {
            ("No memory loaded" as NSString).draw(at: NSPoint(x: 16, y: 12), withAttributes: [
                .font: monoFont,
                .foregroundColor: NSColor(white: 0.5, alpha: 1.0)
            ])
            return
        }

        let totalRows = (chunk.bytes.count + 15) / 16
        let startRow = max(0, Int(floor(dirtyRect.minY / rowHeight)))
        let endRow = min(totalRows - 1, Int(ceil(dirtyRect.maxY / rowHeight)))
        guard startRow <= endRow else { return }
        let asciiStartX = byteX(col: 15) + 34

        for row in startRow...endRow {
            let y = CGFloat(row) * rowHeight + 4
            let rowAddr = chunk.address.adding(Int64(row * 16))

            if row % 2 == 1 {
                NSColor(white: 1.0, alpha: 0.025).setFill()
                NSRect(x: 0, y: y - 2, width: bounds.width, height: rowHeight).fill()
            }

            // Address column
            (rowAddr.formattedHex(width: addressWidth, prefix: true) as NSString).draw(
                at: NSPoint(x: 10, y: y),
                withAttributes: [
                    .font: monoFont,
                    .foregroundColor: NSColor(calibratedRed: 0.55, green: 0.68, blue: 0.85, alpha: 0.9)
                ]
            )

            // 16 Hex bytes + ASCII preview
            for col in 0..<16 {
                let offset = row * 16 + col
                guard offset < chunk.bytes.count else { break }

                let bx = byteX(col: col)
                let isChanged = changedOffsets.contains(offset)
                let isSelected = selectedOffset.map { offset >= $0 && offset < $0 + 8 } ?? false

                if isSelected {
                    NSColor.systemBlue.withAlphaComponent(0.30).setFill()
                    NSRect(x: bx - 2, y: y - 1, width: 22, height: rowHeight - 2).fill()
                } else if isChanged {
                    NSColor.systemOrange.withAlphaComponent(0.28).setFill()
                    NSRect(x: bx - 2, y: y - 1, width: 22, height: rowHeight - 2).fill()
                }

                if chunk.unreadableOffsets.contains(offset) {
                    ("??" as NSString).draw(at: NSPoint(x: bx, y: y), withAttributes: [
                        .font: monoFont,
                        .foregroundColor: NSColor(white: 0.35, alpha: 1.0)
                    ])
                } else {
                    let b = chunk.bytes[offset]
                    let hex = String(format: "%02x", b)
                    let fg: NSColor = isChanged ? .systemOrange : (b == 0 ? NSColor(white: 0.42, alpha: 1.0) : NSColor(white: 0.90, alpha: 1.0))
                    (hex as NSString).draw(at: NSPoint(x: bx, y: y), withAttributes: [
                        .font: isChanged ? boldMonoFont : monoFont,
                        .foregroundColor: fg
                    ])

                    let asciiChar = (b >= 32 && b < 127) ? String(UnicodeScalar(b)) : "."
                    (asciiChar as NSString).draw(at: NSPoint(x: asciiStartX + CGFloat(col) * 8.2, y: y), withAttributes: [
                        .font: monoFont,
                        .foregroundColor: (b >= 32 && b < 127) ? NSColor(calibratedRed: 0.62, green: 0.84, blue: 0.66, alpha: 1.0) : NSColor(white: 0.35, alpha: 1.0)
                    ])
                }
            }
        }
    }
}
