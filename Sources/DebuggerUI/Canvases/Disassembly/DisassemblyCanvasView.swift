import SwiftUI
import DebuggerCore

/// AppKit-backed OllyDbg/x64dbg-style Disassembly canvas with sticky resizable column headers,
/// Bezier jump arrows, taken/not-taken badges, instruction documentation, and token highlighting.
///
/// Pure view: renders a `DisassemblyCanvasModel` and reports `DisassemblyCanvasAction`s.
/// Column widths are view-local state kept by the AppKit views.
public struct DisassemblyCanvasView: NSViewRepresentable {
    public let model: DisassemblyCanvasModel
    public let onAction: (DisassemblyCanvasAction) -> Void

    public init(model: DisassemblyCanvasModel, onAction: @escaping (DisassemblyCanvasAction) -> Void) {
        self.model = model
        self.onAction = onAction
    }

    public func makeNSView(context: Context) -> DisassemblyContainerView {
        DisassemblyContainerView()
    }

    public func updateNSView(_ container: DisassemblyContainerView, context: Context) {
        container.update(model: model, onAction: onAction)
    }
}

// MARK: - Container View (Pinned Header + Scrollable Canvas)

public final class DisassemblyContainerView: NSView {
    private let headerHeight: CGFloat = 26.0
    private let columnLayout = DisassemblyColumnLayout()
    private let headerView: DisassemblyHeaderNSView
    private let scrollView: NSScrollView
    private let canvas: DisassemblyNSView

    private var cachedDocArch: TargetArchitecture?
    private var cachedDocSyntax: DisassemblySyntax?
    private var cachedDocItems: [DisassemblyItem] = []

    override public var isFlipped: Bool { true }

    public override init(frame frameRect: NSRect) {
        self.headerView = DisassemblyHeaderNSView(columnLayout: columnLayout)
        self.scrollView = NSScrollView()
        self.canvas = DisassemblyNSView(columnLayout: columnLayout)
        super.init(frame: frameRect)

        // macOS 14+ defaults clipsToBounds to false; keep AppKit drawing from spilling over SwiftUI siblings.
        clipsToBounds = true
        headerView.clipsToBounds = true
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

    func update(model: DisassemblyCanvasModel, onAction: @escaping (DisassemblyCanvasAction) -> Void) {
        let pcChanged = canvas.activePC != model.activePC
        let selectionMoved = canvas.model.selectedAddress != model.selectedAddress || cachedDocItems != model.items

        if cachedDocArch != model.architecture || cachedDocSyntax != model.syntax || cachedDocItems != model.items {
            canvas.documentationByAddress = DisassemblyDocumentation.map(
                items: model.items, architecture: model.architecture, syntax: model.syntax)
            cachedDocArch = model.architecture
            cachedDocSyntax = model.syntax
            cachedDocItems = model.items
        }

        canvas.model = model
        canvas.onAction = onAction

        headerView.visibleColumns = model.visibleColumns
        headerView.onAction = onAction

        columnLayout.updateAutoWidths(
            items: model.items,
            documentationByAddress: canvas.documentationByAddress,
            addressWidth: model.addressWidth,
            monoFont: canvas.monoFont,
            boldMonoFont: canvas.boldMonoFont,
            smallMonoFont: canvas.smallMonoFont,
            docSummaryFont: canvas.docSummaryFont
        )

        updateCanvasGeometry()

        if pcChanged, let pc = model.activePC,
           let row = DisassemblyCanvasModel.row(ofInstructionAt: pc, in: model.items) {
            let targetY = CGFloat(row) * canvas.rowHeight
            let visible = scrollView.documentVisibleRect
            if targetY < visible.minY + 40 || targetY > visible.maxY - 60 {
                canvas.scrollToVisible(NSRect(x: 0, y: max(0, targetY - 100), width: 10, height: 220))
            }
        } else if selectionMoved, let selected = model.selectedAddress,
                  let row = DisassemblyCanvasModel.row(ofInstructionAt: selected, in: model.items) {
            // A jump or a new listing (e.g. a whole section) whose selection is off screen.
            let targetY = CGFloat(row) * canvas.rowHeight
            let visible = scrollView.documentVisibleRect
            if targetY < visible.minY || targetY + canvas.rowHeight > visible.maxY {
                canvas.scrollToVisible(NSRect(x: 0, y: max(0, targetY - 100), width: 10, height: 220))
            }
        }
    }

    private func updateCanvasGeometry() {
        let minWidth = max(scrollView.contentSize.width, columnLayout.totalWidth(visibleColumns: canvas.visibleColumns) + 24)
        let height = max(scrollView.contentSize.height, CGFloat(max(canvas.items.count, 1)) * canvas.rowHeight + 24)
        if canvas.frame.width != minWidth || canvas.frame.height != height {
            canvas.frame = NSRect(x: 0, y: 0, width: minWidth, height: height)
        }
        headerView.horizontalScrollOffset = scrollView.contentView.bounds.origin.x
        headerView.needsDisplay = true
        canvas.needsDisplay = true
    }
}
