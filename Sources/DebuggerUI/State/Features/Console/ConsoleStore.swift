import Foundation
import Observation
import DebuggerCore

/// Debugger console and QEMU monitor output, and their command lines.
@Observable
@MainActor
public final class ConsoleStore {
    /// Oldest lines are dropped beyond this many.
    public static let maxLines = 2000

    public private(set) var lines: [ConsoleLine] = []

    @ObservationIgnored weak var session: (any DebugSession)?
    /// Raw output in arrival order; one consumer formats it off the main actor, keeping that order.
    @ObservationIgnored private let input: AsyncStream<RawEntry>.Continuation

    struct RawEntry: Sendable {
        let stream: ConsoleStream
        let text: String
        let timestamp: Date
    }

    /// `wireFormatters` render backends' tagged wire / stderr lines (see `WireLogFormatter`).
    init(wireFormatters: @escaping @Sendable () -> [any WireLogFormatter] = { [] }) {
        let (entries, input) = AsyncStream.makeStream(of: RawEntry.self)
        self.input = input
        let pipeline = ConsoleLogPipeline(wireFormatters: wireFormatters) { [weak self] batch in
            await self?.appendFormatted(batch)
        }
        Task.detached(priority: .utility) {
            for await entry in entries {
                await pipeline.enqueue(stream: entry.stream, text: entry.text, timestamp: entry.timestamp)
            }
        }
    }

    deinit {
        input.finish()
    }

    /// Queues `text` for formatting; lines appear in the order they were appended, in batches.
    public func append(_ stream: ConsoleStream, _ text: String) {
        input.yield(RawEntry(stream: stream, text: text, timestamp: Date()))
    }

    public func clear() {
        lines.removeAll()
    }

    /// Removes the lines of `streams` only (the Console and QEMU Monitor panels clear their own).
    public func clear(_ streams: Set<ConsoleStream>) {
        lines.removeAll { streams.contains($0.stream) }
    }

    /// Runs a debugger console command, echoing it and its output.
    public func execute(_ command: String) {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let session else { return }
        append(.debugger, "(gdb) \(trimmed)\n")
        session.runBackendAction { backend in
            let out = try await backend.executeConsoleCommand(trimmed)
            if !out.isEmpty {
                self.append(.debugger, out)
            }
            await session.refreshAll(forceFull: false)
        }
    }

    /// Runs a QEMU monitor command; a reset command triggers a full re-sync.
    public func executeMonitor(_ command: String) {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let session else { return }
        append(.monitor, "(qemu) \(trimmed)\n")
        session.runBackendAction { backend in
            let out = try await backend.executeMonitorCommand(trimmed)
            if !out.isEmpty {
                self.append(.monitor, out)
            }
            if trimmed.contains("reset") {
                await session.refreshAll(forceFull: true)
            }
        }
    }

    private func appendFormatted(_ batch: [ConsoleLine]) {
        guard !batch.isEmpty else { return }
        lines = Self.appending(batch, to: lines, limit: Self.maxLines)
    }

    /// Appends and keeps only the newest `limit` lines.
    static func appending<T>(_ batch: [T], to lines: [T], limit: Int) -> [T] {
        var result = lines
        result.append(contentsOf: batch)
        if result.count > limit {
            result.removeFirst(result.count - limit)
        }
        return result
    }
}
