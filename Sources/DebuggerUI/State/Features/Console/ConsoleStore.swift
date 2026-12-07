import Foundation
import Observation
import DebuggerCore

/// Debugger console, QEMU monitor and wire-log output, and the command lines.
@Observable
@MainActor
public final class ConsoleStore {
    /// Oldest lines are dropped beyond this many, in `lines` and `wireLines` each.
    public static let maxLines = 2000

    /// Every stream but `.wire`, for the Console, debugger and QEMU Monitor panels.
    public private(set) var lines: [ConsoleLine] = []
    /// `.wire` lines, for the Wire Log panel. Kept apart so a burst of protocol traffic
    /// neither pushes the program's output out of `lines` nor redraws the console.
    public private(set) var wireLines: [ConsoleLine] = []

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
        wireLines.removeAll()
    }

    /// Removes the lines of `streams` only (each console panel clears its own).
    public func clear(_ streams: Set<ConsoleStream>) {
        lines.removeAll { streams.contains($0.stream) }
        if streams.contains(.wire) { wireLines.removeAll() }
    }

    /// Runs a debugger console command, echoing it and its output.
    public func execute(_ command: String) {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let session else { return }
        append(.debugger, "\(DebuggerPanelModel.prompt(for: session.backend?.debuggerName)) \(trimmed)\n")
        session.runBackendAction { backend in
            do {
                let out = try await backend.executeConsoleCommand(trimmed)
                if !out.isEmpty {
                    self.append(.debugger, out)
                }
            } catch BackendError.commandFailed(_, let message) {
                // The debugger's own error reply, as its command line would print it.
                self.append(.debugger, message + "\n")
                return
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
            let out: String
            do {
                out = try await backend.executeMonitorCommand(trimmed)
            } catch BackendError.commandFailed(_, let message) {
                self.append(.monitor, message + "\n")
                return
            }
            if !out.isEmpty {
                self.append(.monitor, out)
            }
            if trimmed.contains("reset") {
                await session.refreshAll(forceFull: true)
            }
        }
    }

    private func appendFormatted(_ batch: [ConsoleLine]) {
        let wire = batch.filter { $0.stream == .wire }
        let other = wire.isEmpty ? batch : batch.filter { $0.stream != .wire }
        // Only touch what changed, so a wire-only batch doesn't redraw the console.
        if !other.isEmpty { lines = Self.appending(other, to: lines, limit: Self.maxLines) }
        if !wire.isEmpty { wireLines = Self.appending(wire, to: wireLines, limit: Self.maxLines) }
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
