import Foundation
import Observation
import DebuggerCore

/// Open source files, the file browser list, search roots, and the active / PC / highlighted lines.
@Observable
@MainActor
public final class SourceStore {
    public internal(set) var activeFile: String?
    public internal(set) var activeLines: [String] = []
    /// Line of the program counter in `pcFile`.
    public internal(set) var activeLine: Int?
    /// File the program counter is in.
    public internal(set) var pcFile: String?
    public internal(set) var highlightedLine: Int?
    /// Set when debug info names a file that could not be found locally.
    public internal(set) var missingPath: String?
    public internal(set) var tabs: [OpenSourceTab] = []
    public internal(set) var availableFiles: [String] = []
    /// Local folders searched for source files, most recent first.
    public internal(set) var searchRoots: [String] = []

    @ObservationIgnored weak var session: (any DebugSession)?
    @ObservationIgnored private let cache = SourceFileCache()

    init() {}

    /// Adds a search folder and retries loading the innermost frame's source.
    public func addSearchRoot(_ folderPath: String) {
        guard !folderPath.isEmpty else { return }
        if !searchRoots.contains(folderPath) {
            searchRoots.insert(folderPath, at: 0)
        }
        Task {
            await cache.clear()
            if let loc = session?.topFrameLocation {
                await load(location: loc)
            }
        }
    }

    /// Rebuilds the file browser list from the backend, frames, breakpoints, open tabs, and a
    /// background scan of the first three search roots.
    public func refreshAvailableFiles() async {
        var groups: [[String]] = []
        if let backend = session?.backend, let backendFiles = try? await backend.fetchSourceFiles() {
            groups.append(backendFiles)
        }
        groups.append(session?.referencedSourcePaths ?? [])
        groups.append(tabs.map(\.path))

        let roots = Array(searchRoots.prefix(3))
        groups.append(await Task.detached(priority: .utility) { Self.scanSourceFiles(roots: roots) }.value)

        availableFiles = Self.mergedFileList(groups)
    }

    /// Opens a file (optionally at a line) and syncs the disassembly to it.
    public func open(path: String, line: Int? = nil) {
        Task {
            await load(location: SourceLocation(file: path, fullPath: path, line: line ?? 1), isActivePC: false)
            if let line {
                highlightedLine = line
            }
            if let activePath = activeFile {
                await session?.syncWorkspaceToSourceFile(path: activePath, line: line)
            }
        }
    }

    public func selectTab(path: String) {
        guard let tab = tabs.first(where: { $0.path == path }) else { return }
        activeFile = tab.path
        activeLines = tab.lines
        missingPath = nil
        let isPCFile = tab.path == pcFile
        highlightedLine = isPCFile ? activeLine : nil
        Task {
            await session?.syncWorkspaceToSourceFile(path: tab.path, line: isPCFile ? activeLine : nil)
        }
    }

    /// Closes a tab; closing the active tab activates its neighbour.
    public func closeTab(path: String) {
        guard let idx = tabs.firstIndex(where: { $0.path == path }) else { return }
        tabs.remove(at: idx)
        guard activeFile == path else { return }
        if let next = Self.nextTabIndex(afterClosing: idx, remaining: tabs.count) {
            selectTab(path: tabs[next].path)
        } else {
            activeFile = nil
            activeLines = []
            highlightedLine = nil
        }
    }

    /// Closes the tab being shown, if it is one.
    public func closeActiveTab() {
        guard let activeFile, tabs.contains(where: { $0.path == activeFile }) else { return }
        closeTab(path: activeFile)
    }

    /// Shows the tab `offset` places from the active one, wrapping around.
    public func selectAdjacentTab(offset: Int) {
        guard let path = Self.adjacentTabPath(tabs.map(\.path), active: activeFile, offset: offset) else { return }
        selectTab(path: path)
    }

    public func highlight(line: Int?) {
        highlightedLine = line
    }

    /// Shows a source location, from an open tab when possible, else via the cache / search roots / backend.
    /// With `isActivePC`, also marks the file as the PC's file.
    func load(location: SourceLocation, isActivePC: Bool = false) async {
        if let existing = tabs.first(where: { $0.path == location.fullPath || location.matches(filePath: $0.path) }) {
            show(path: existing.path, lines: existing.lines, isActivePC: isActivePC)
            return
        }

        if let loaded = await cache.lines(
            for: location.fullPath,
            relativeFile: location.file,
            searchRoots: searchRoots,
            backend: session?.backend
        ) {
            let tab = OpenSourceTab(path: loaded.resolvedPath, lines: loaded.lines)
            if !tabs.contains(where: { $0.path == tab.path }) {
                tabs.append(tab)
            }
            show(path: tab.path, lines: tab.lines, isActivePC: isActivePC)
            if !availableFiles.contains(tab.path) {
                availableFiles.append(tab.path)
            }
        } else {
            activeFile = location.fullPath
            activeLines = []
            missingPath = location.fullPath
            if isActivePC { pcFile = location.fullPath }
        }
    }

    private func show(path: String, lines: [String], isActivePC: Bool) {
        activeFile = path
        activeLines = lines
        missingPath = nil
        if isActivePC { pcFile = path }
    }

    /// Marks where the program counter is; does not load the file.
    func setPCLine(_ line: Int) {
        activeLine = line
        highlightedLine = line
    }

    /// For a stop in code without source (a system library, say): forgets the previous PC line, so
    /// the pane no longer marks a line the program has left, and shows `nearest` (the selected
    /// frame's line, or the innermost caller with source) highlighted but not marked as the PC.
    func showStopWithoutSource(nearest: SourceLocation?) async {
        activeLine = nil
        pcFile = nil
        highlightedLine = nil
        guard let nearest else { return }
        await load(location: nearest)
        highlightedLine = nearest.line
    }

    /// Clears everything for a new session; the connection's working directory becomes the first search root.
    func reset(for config: TargetConnectionConfig) async {
        await cache.clear()
        highlightedLine = nil
        activeFile = nil
        activeLines = []
        activeLine = nil
        pcFile = nil
        tabs = []
        availableFiles = []
        missingPath = nil
        searchRoots = Self.seededRoots(workingDirectory: config.workingDirectory, existing: searchRoots)
    }

    // MARK: - Pure helpers

    static func seededRoots(workingDirectory: String, existing: [String]) -> [String] {
        var roots: [String] = []
        if !workingDirectory.isEmpty {
            roots.append(workingDirectory)
        }
        for root in existing where !roots.contains(root) {
            roots.append(root)
        }
        return roots
    }

    /// Trims, drops blanks and duplicates (first occurrence wins), and sorts by file name.
    static func mergedFileList(_ groups: [[String]]) -> [String] {
        var seen = Set<String>()
        var files: [String] = []
        for path in groups.joined() {
            let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, seen.insert(trimmed).inserted {
                files.append(trimmed)
            }
        }
        return files.sorted {
            ($0 as NSString).lastPathComponent.localizedCaseInsensitiveCompare(($1 as NSString).lastPathComponent) == .orderedAscending
        }
    }

    /// Index of the tab to activate after closing `index`; nil when no tabs remain.
    static func nextTabIndex(afterClosing index: Int, remaining: Int) -> Int? {
        remaining == 0 ? nil : min(index, remaining - 1)
    }

    /// The tab `offset` places from `active`, wrapping around; the first (or, going back, the
    /// last) when `active` isn't a tab. Nil when that is `active` itself or there are no tabs.
    nonisolated static func adjacentTabPath(_ paths: [String], active: String?, offset: Int) -> String? {
        guard !paths.isEmpty else { return nil }
        guard let index = active.flatMap({ paths.firstIndex(of: $0) }) else {
            return offset < 0 ? paths.last : paths.first
        }
        let next = ((index + offset) % paths.count + paths.count) % paths.count
        return next == index ? nil : paths[next]
    }

    /// Source files under `roots` (at most 400 per root), skipping build output folders.
    nonisolated static func scanSourceFiles(roots: [String]) -> [String] {
        let allowedExts: Set<String> = ["c", "h", "cc", "cpp", "cxx", "hpp", "hh", "m", "mm", "s", "S", "asm", "rs", "swift", "go"]
        let skippedDirs: Set<String> = ["build", ".build", "DerivedData", "node_modules", "target"]
        let fm = FileManager.default
        var found: [String] = []
        for root in roots where fm.fileExists(atPath: root) {
            guard let enumerator = fm.enumerator(
                at: URL(fileURLWithPath: root),
                includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }
            var count = 0
            while let url = enumerator.nextObject() as? URL {
                if skippedDirs.contains(url.lastPathComponent) {
                    enumerator.skipDescendants()
                    continue
                }
                if allowedExts.contains(url.pathExtension) {
                    found.append(url.path)
                    count += 1
                    if count >= 400 { break }
                }
            }
        }
        return found
    }
}
