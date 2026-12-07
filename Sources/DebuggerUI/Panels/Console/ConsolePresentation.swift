import Foundation
import DebuggerCore

/// Display-ready data for one console line, shared by every console-style panel.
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

/// Complete input for the console panel view: the debugged program's output, and nothing else.
public struct ConsolePanelModel: Equatable, Sendable {
    public let rows: [ConsoleRowModel]

    public static let emptyMessage = "Output from the debugged program appears here."
    /// Streams the console shows, and clears.
    public static let streams: Set<ConsoleStream> = [.target]

    public init(rows: [ConsoleRowModel]) {
        self.rows = rows
    }

    public static func make(lines: [ConsoleLine]) -> ConsolePanelModel {
        ConsolePanelModel(
            rows: lines
                .filter { streams.contains($0.stream) }
                .map { ConsoleRowModel(line: $0, prettyPrint: false) }
        )
    }
}

/// User intents emitted by the console panel.
public enum ConsolePanelAction: Hashable, Sendable {
    case clear
}
