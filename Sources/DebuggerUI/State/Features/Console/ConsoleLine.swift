import Foundation
import DebuggerCore

public struct ConsoleLine: Identifiable, Sendable {
    public let id = UUID()
    public let timestamp: Date
    public let stream: ConsoleStream
    public let text: String
    public let prettySpans: [StyledLogSpan]
    public let compactSpans: [StyledLogSpan]

    public init(
        stream: ConsoleStream,
        text: String,
        timestamp: Date = Date(),
        prettySpans: [StyledLogSpan],
        compactSpans: [StyledLogSpan]
    ) {
        self.timestamp = timestamp
        self.stream = stream
        self.text = text
        self.prettySpans = prettySpans
        self.compactSpans = compactSpans
    }

    public init(stream: ConsoleStream, text: String, timestamp: Date = Date()) {
        self.timestamp = timestamp
        self.stream = stream
        self.text = text
        self.prettySpans = LogPrettyFormatter.formatConsoleEntry(
            stream: stream,
            text: text,
            timestamp: timestamp,
            prettyPrint: true
        )
        self.compactSpans = LogPrettyFormatter.formatConsoleEntry(
            stream: stream,
            text: text,
            timestamp: timestamp,
            prettyPrint: false
        )
    }
}

/// Formats and batches debugger console & log output off the MainActor so large
/// outputs never stall the UI.
actor ConsoleLogPipeline {
    private var pending: [ConsoleLine] = []
    private var flushTask: Task<Void, Never>?
    private let onFlush: @Sendable ([ConsoleLine]) async -> Void
    private let maxPayloadChars = 8_000
    private let maxBatchSize = 24

    init(onFlush: @escaping @Sendable ([ConsoleLine]) async -> Void) {
        self.onFlush = onFlush
    }

    func enqueue(stream: ConsoleStream, text: String, timestamp: Date) async {
        let boundedText: String
        if text.count > maxPayloadChars {
            let extra = text.count - maxPayloadChars
            boundedText = String(text.prefix(maxPayloadChars)) + " … [truncated \(extra) chars]\n"
        } else {
            boundedText = text
        }

        let pretty = LogPrettyFormatter.formatConsoleEntry(
            stream: stream,
            text: boundedText,
            timestamp: timestamp,
            prettyPrint: true
        )
        guard !pretty.isEmpty else { return }
        let compact = LogPrettyFormatter.formatConsoleEntry(
            stream: stream,
            text: boundedText,
            timestamp: timestamp,
            prettyPrint: false
        )

        let line = ConsoleLine(
            stream: stream,
            text: boundedText,
            timestamp: timestamp,
            prettySpans: pretty,
            compactSpans: compact
        )
        pending.append(line)

        if pending.count >= maxBatchSize {
            await flushNow()
        } else if flushTask == nil {
            flushTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 55_000_000)
                await self?.flushNow()
            }
        }
    }

    func flushNow() async {
        flushTask?.cancel()
        flushTask = nil
        guard !pending.isEmpty else { return }
        let batch = pending
        pending.removeAll(keepingCapacity: true)
        await onFlush(batch)
    }
}
