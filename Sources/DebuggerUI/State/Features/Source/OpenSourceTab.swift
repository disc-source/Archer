import Foundation

/// A source file loaded into a tab above the source canvas.
public struct OpenSourceTab: Identifiable, Hashable, Sendable {
    public var id: String { path }
    public let path: String
    public let displayName: String
    public let lines: [String]

    public init(path: String, lines: [String]) {
        self.path = path
        self.displayName = (path as NSString).lastPathComponent
        self.lines = lines
    }
}
