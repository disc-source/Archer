import Foundation

/// Loads and caches source files from disk (with smart search roots) or backend-provided virtual sources.
public actor SourceFileCache {
    private var cache: [String: [String]] = [:]

    public init() {}

    public func lines(
        for fullPath: String,
        relativeFile: String? = nil,
        searchRoots: [String] = [],
        backend: (any DebuggerBackend)?
    ) async -> (resolvedPath: String, lines: [String])? {
        if let cached = cache[fullPath] {
            return (fullPath, cached)
        }

        // 1. Check backend-provided virtual source (e.g. Mock fixtures)
        if let virtual = await backend?.fetchVirtualSource(path: fullPath) {
            let split = virtual.components(separatedBy: .newlines)
            cache[fullPath] = split
            return (fullPath, split)
        }
        if let rel = relativeFile, rel != fullPath,
           let virtual = await backend?.fetchVirtualSource(path: rel) {
            let split = virtual.components(separatedBy: .newlines)
            cache[fullPath] = split
            return (rel, split)
        }

        // 2. Check exact paths on local disk
        let fm = FileManager.default
        for direct in [fullPath, relativeFile].compactMap({ $0 }) where !direct.isEmpty {
            if fm.fileExists(atPath: direct),
               let content = try? String(contentsOfFile: direct, encoding: .utf8) {
                let split = content.components(separatedBy: .newlines)
                cache[fullPath] = split
                return (direct, split)
            }
        }

        // 3. Search relative to symbol directory, working directory, and user-chosen source roots
        let candidateSuffixes = buildSuffixCandidates(fullPath: fullPath, relativeFile: relativeFile)
        for root in searchRoots where !root.isEmpty {
            for suffix in candidateSuffixes {
                let candidate = (root as NSString).appendingPathComponent(suffix)
                if fm.fileExists(atPath: candidate),
                   let content = try? String(contentsOfFile: candidate, encoding: .utf8) {
                    let split = content.components(separatedBy: .newlines)
                    cache[fullPath] = split
                    return (candidate, split)
                }
            }
        }

        return nil
    }

    public func clear() {
        cache.removeAll()
    }

    private func buildSuffixCandidates(fullPath: String, relativeFile: String?) -> [String] {
        var suffixes: [String] = []
        if let rel = relativeFile, !rel.isEmpty {
            let cleaned = rel.hasPrefix("/") ? String(rel.dropFirst()) : rel
            suffixes.append(cleaned)
        }
        let comps = (fullPath as NSString).pathComponents.filter { $0 != "/" && !$0.isEmpty }
        // Try trailing 4, 3, 2, 1 path components (handles Docker/VM build path prefixes like /workspace/src/main.c)
        let maxDepth = min(4, comps.count)
        if maxDepth >= 1 {
            for depth in stride(from: maxDepth, through: 1, by: -1) {
                let suffix = comps.suffix(depth).joined(separator: "/")
                if !suffixes.contains(suffix) {
                    suffixes.append(suffix)
                }
            }
        }
        return suffixes
    }
}
