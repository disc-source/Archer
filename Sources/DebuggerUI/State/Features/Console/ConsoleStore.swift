import Foundation
import Observation
import DebuggerCore

/// Debugger console output and the debugger / QEMU monitor command line.
@Observable
@MainActor
public final class ConsoleStore {
    /// Oldest lines are dropped beyond this many.
    public static let maxLines = 2000

    public private(set) var lines: [ConsoleLine] = []

    @ObservationIgnored weak var session: (any DebugSession)?
    @ObservationIgnored private var pipeline: ConsoleLogPipeline?

    init() {
        pipeline = ConsoleLogPipeline { [weak self] batch in
            await MainActor.run {
                self?.appendFormatted(batch)
            }
        }
    }

    /// Formats `text` off the main actor and appends it in batches.
    public func append(_ stream: ConsoleStream, _ text: String) {
        guard let pipeline else { return }
        let now = Date()
        Task.detached(priority: .utility) {
            await pipeline.enqueue(stream: stream, text: text, timestamp: now)
        }
    }

    public func clear() {
        lines.removeAll()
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
