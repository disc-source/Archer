import Foundation
import DebuggerCore

/// Which console streams are visible. QEMU monitor and wire traffic have their own panels
/// and never show here.
public enum ConsoleStreamFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case debugger = "Console"
    case target = "Target"
    case logs = "Logs"

    public var id: String { rawValue }

    public func matches(_ stream: ConsoleStream) -> Bool {
        switch self {
        case .all:      return stream != .monitor && stream != .wire
        case .debugger: return stream == .debugger
        case .target:   return stream == .target
        case .logs:     return stream == .log
        }
    }
}

/// Display-ready data for one console line.
public struct ConsoleRowModel: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let stream: ConsoleStream
    /// Already chosen between pretty and compact rendering.
    public let spans: [StyledLogSpan]

    public init(id: UUID = UUID(), stream: ConsoleStream, spans: [StyledLogSpan]) {
        self.id = id
        self.stream = stream
        self.spans = spans
    }

    public init(line: ConsoleLine, prettyPrint: Bool) {
        self.init(id: line.id, stream: line.stream, spans: prettyPrint ? line.prettySpans : line.compactSpans)
    }
}

/// Complete input for the console panel view.
public struct ConsolePanelModel: Equatable, Sendable {
    public let rows: [ConsoleRowModel]

    public static let prompt = "(gdb)"
    public static let placeholder = "Enter debugger command…"
    public static let empty = ConsolePanelModel(rows: [])
    /// Streams the console shows, and clears.
    public static let streams: Set<ConsoleStream> = [.debugger, .target, .log]

    public init(rows: [ConsoleRowModel]) {
        self.rows = rows
    }

    public static func make(lines: [ConsoleLine], filter: ConsoleStreamFilter, prettyPrint: Bool) -> ConsolePanelModel {
        ConsolePanelModel(
            rows: lines
                .filter { filter.matches($0.stream) }
                .map { ConsoleRowModel(line: $0, prettyPrint: prettyPrint) }
        )
    }
}

/// User intents emitted by the console panel.
public enum ConsolePanelAction: Hashable, Sendable {
    case execute(command: String)
    case clear
}
