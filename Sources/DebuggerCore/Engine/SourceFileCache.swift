import Foundation

/// Loads and caches source files from disk or backend-provided virtual fixtures.
public actor SourceFileCache {
    private var cache: [String: [String]] = [:]

    public init() {}

    public func lines(for path: String, backend: (any DebuggerBackend)?) async -> [String]? {
        if let cached = cache[path] {
            return cached
        }
        if let virtual = await backend?.fetchVirtualSource(path: path) {
            let split = virtual.components(separatedBy: .newlines)
            cache[path] = split
            return split
        }
        if FileManager.default.fileExists(atPath: path),
           let content = try? String(contentsOfFile: path, encoding: .utf8) {
            let split = content.components(separatedBy: .newlines)
            cache[path] = split
            return split
        }
        return nil
    }

    public func clear() {
        cache.removeAll()
    }
}
