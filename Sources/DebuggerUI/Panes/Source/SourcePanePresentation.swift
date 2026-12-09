import Foundation
import DebuggerCore

/// One open-file tab above the source canvas.
public struct SourceTabModel: Identifiable, Hashable, Sendable {
    public enum Marker: Hashable, Sendable {
        /// The program counter is in this file (yellow dot). Wins over `.breakpoint`.
        case pc
        /// The file has at least one breakpoint (red dot).
        case breakpoint
        case none
    }

    public var id: String { path }
    public let path: String
    public let displayName: String
    public let isActive: Bool
    public let marker: Marker

    public init(path: String, displayName: String, isActive: Bool, marker: Marker) {
        self.path = path
        self.displayName = displayName
        self.isActive = isActive
        self.marker = marker
    }

    public static func make(tabs: [OpenSourceTab], activeFile: String?, pcFile: String?, breakpoints: [Breakpoint]) -> [SourceTabModel] {
        tabs.map { tab in
            let marker: Marker
            if tab.path == pcFile {
                marker = .pc
            } else if breakpoints.contains(where: { $0.location?.matches(filePath: tab.path) == true }) {
                marker = .breakpoint
            } else {
                marker = .none
            }
            return SourceTabModel(path: tab.path, displayName: tab.displayName, isActive: tab.path == activeFile, marker: marker)
        }
    }
}

/// Title row above the tabs.
public struct SourcePaneHeaderModel: Hashable, Sendable {
    public let title: String
    /// "Line N", shown only while viewing the file the PC is in.
    public let pcLineText: String?

    public init(title: String, pcLineText: String?) {
        self.title = title
        self.pcLineText = pcLineText
    }

    public static func make(activeFile: String?, pcFile: String?, activeLine: Int?) -> SourcePaneHeaderModel {
        let isViewingPCFile = SourceCanvasViewModel.isViewingPCFile(activeFile: activeFile, pcFile: pcFile)
        return SourcePaneHeaderModel(
            title: activeFile ?? "No Source Loaded",
            pcLineText: isViewingPCFile ? activeLine.map { "Line \($0)" } : nil
        )
    }
}

/// What fills the area below the tabs.
public enum SourcePaneContent: Hashable, Sendable {
    case canvas(SourceCanvasViewModel)
    /// Debug info names a file that could not be found locally.
    case missing(path: String)
    /// Paused where the debug info names no source file (none was built in, or it's a library
    /// without it). `canLoadSymbols` offers loading a dSYM.
    case noDebugInfo(canLoadSymbols: Bool)
    case noFile

    /// The canvas when the file has text, else why there is nothing to show.
    public static func make(canvas: SourceCanvasViewModel, missingPath: String?,
                            pausedWithoutSource: Bool = false, canLoadSymbols: Bool = false) -> SourcePaneContent {
        if !canvas.document.lines.isEmpty { return .canvas(canvas) }
        if let missingPath { return .missing(path: missingPath) }
        if pausedWithoutSource { return .noDebugInfo(canLoadSymbols: canLoadSymbols) }
        return .noFile
    }
}

/// One row of the source files browser popover.
public struct SourceFileBrowserRow: Identifiable, Hashable, Sendable {
    public var id: String { path }
    public let path: String
    public let fileName: String
    public let isOpen: Bool

    public init(path: String, isOpen: Bool) {
        self.path = path
        self.fileName = (path as NSString).lastPathComponent
        self.isOpen = isOpen
    }

    /// Case-insensitive substring filter on the full path; blank query keeps everything.
    public static func filter(files: [String], query: String, openPaths: Set<String>) -> [SourceFileBrowserRow] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matching = trimmed.isEmpty ? files : files.filter { $0.localizedCaseInsensitiveContains(trimmed) }
        return matching.map { SourceFileBrowserRow(path: $0, isOpen: openPaths.contains($0)) }
    }
}

/// Everything the source pane renders: header, tabs, files browser, and the canvas or an empty state.
public struct SourcePaneModel: Hashable, Sendable {
    public let header: SourcePaneHeaderModel
    public let tabs: [SourceTabModel]
    public let content: SourcePaneContent
    public let availableFiles: [String]
    public let openPaths: Set<String>

    public init(header: SourcePaneHeaderModel, tabs: [SourceTabModel], content: SourcePaneContent, availableFiles: [String], openPaths: Set<String>) {
        self.header = header
        self.tabs = tabs
        self.content = content
        self.availableFiles = availableFiles
        self.openPaths = openPaths
    }

    public static func make(
        activeFile: String?,
        activeLine: Int?,
        pcFile: String?,
        activeLines: [String],
        missingPath: String?,
        openTabs: [OpenSourceTab],
        breakpoints: [Breakpoint],
        availableFiles: [String],
        highlightedLine: Int? = nil,
        disassembly: [DisassemblyItem] = [],
        locals: [VariableNode] = [],
        isPaused: Bool = false,
        activePC: Address? = nil,
        frameIndex: Int = 0,
        threadID: String? = nil,
        frameLocation: SourceLocation? = nil,
        canLoadSymbols: Bool = false
    ) -> SourcePaneModel {
        let canvas = SourceCanvasViewModel.make(
            activeFile: activeFile, pcFile: pcFile, lines: activeLines, pcLine: activeLine,
            highlightedLine: highlightedLine, breakpoints: breakpoints, disassembly: disassembly, locals: locals,
            isPaused: isPaused, activePC: activePC, frameIndex: frameIndex, threadID: threadID,
            frameLocation: frameLocation)
        return SourcePaneModel(
            header: .make(activeFile: activeFile, pcFile: pcFile, activeLine: activeLine),
            tabs: SourceTabModel.make(tabs: openTabs, activeFile: activeFile, pcFile: pcFile, breakpoints: breakpoints),
            content: .make(canvas: canvas, missingPath: missingPath,
                           pausedWithoutSource: isPaused && activePC != nil && pcFile == nil,
                           canLoadSymbols: canLoadSymbols),
            availableFiles: availableFiles,
            openPaths: Set(openTabs.map(\.path))
        )
    }
}

/// User intents emitted by the source pane: its chrome, and its canvas wrapped in `.canvas`.
public enum SourcePaneAction: Hashable, Sendable {
    case refreshFiles
    case openFile(path: String)
    case selectTab(path: String)
    case closeTab(path: String)
    case addSearchRoot(path: String)
    /// Load a debug-symbol file (a dSYM) for the target.
    case loadDebugSymbols(path: String)
    /// Switch to the Low-Level perspective, for code without source.
    case showLowLevel
    case canvas(SourceCanvasAction)
}
