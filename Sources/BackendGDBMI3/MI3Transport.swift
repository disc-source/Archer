import Foundation
import os
import DebuggerCore

public struct MI3CommandResponse: Sendable {
    public let resultClass: String
    public let results: [String: MI3Value]
    public let capturedConsole: String

    public init(resultClass: String, results: [String: MI3Value], capturedConsole: String = "") {
        self.resultClass = resultClass
        self.results = results
        self.capturedConsole = capturedConsole
    }

    public var isError: Bool { resultClass == "error" }
    public var errorMessage: String {
        results["msg"]?.stringValue ?? "Unknown GDB/MI3 error"
    }
}

/// Manages a GDB subprocess (local cross-GDB or SSH GDB) with strictly FIFO stdout framing
/// and serialized tokenized MI3 command execution so large (>4KB) responses never scramble or race.
public actor MI3Transport {
    private var process: Process?
    private var stdinPipe: Pipe?
    private var stdoutPipe: Pipe?
    private var stderrPipe: Pipe?

    private var rawStdoutContinuation: AsyncStream<Data>.Continuation?
    private var stdoutPumpTask: Task<Void, Never>?
    private var stderrPumpTask: Task<Void, Never>?

    private var nextToken: UInt64 = 1
    private var activeToken: UInt64?
    private var activeContinuation: CheckedContinuation<MI3CommandResponse, Error>?
    private var captureActiveConsole: Bool = false
    private var captureBuffer: String = ""
    private var commandWaiters: [CheckedContinuation<Void, Error>] = []

    private var lineBuffer = Data()
    private let parser = MI3Parser()
    private let logTraffic: Bool

    private let recordContinuation: AsyncStream<MI3Record>.Continuation
    public nonisolated let records: AsyncStream<MI3Record>

    /// `logTraffic` echoes MI3 commands and records to the wire log and stdout (`--log-traffic`).
    public init(logTraffic: Bool = false) {
        self.logTraffic = logTraffic
        var cont: AsyncStream<MI3Record>.Continuation!
        self.records = AsyncStream<MI3Record> { continuation in
            cont = continuation
        }
        self.recordContinuation = cont
    }

    public func start(executable: String, arguments: [String], workingDirectory: String?) throws {
        guard process == nil else {
            throw BackendError.alreadyConnected
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments
        if let cwd = workingDirectory, !cwd.isEmpty {
            proc.currentDirectoryURL = URL(fileURLWithPath: cwd)
        }

        let inPipe = Pipe()
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        // Strictly FIFO ordered stream of stdout byte chunks (eliminates Task reordering corruption)
        let (dataStream, dataCont) = AsyncStream<Data>.makeStream(bufferingPolicy: .unbounded)
        self.rawStdoutContinuation = dataCont

        self.stdoutPumpTask = Task { [weak self] in
            for await chunk in dataStream {
                await self?.handleStdoutData(chunk)
            }
        }

        outPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                dataCont.finish()
                return
            }
            dataCont.yield(data)
        }

        // stderr chunks go through their own FIFO stream too: a Task per chunk could reorder them.
        let (errStream, errCont) = AsyncStream<String>.makeStream(bufferingPolicy: .unbounded)
        self.stderrPumpTask = Task { [weak self] in
            for await text in errStream {
                await self?.emitLog(text)
            }
        }

        errPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                errCont.finish()
                return
            }
            if let text = String(data: data, encoding: .utf8) {
                errCont.yield(text)
            }
        }

        proc.terminationHandler = { [weak self] terminated in
            dataCont.finish()
            Task { await self?.handleTermination(status: terminated.terminationStatus) }
        }

        do {
            try proc.run()
        } catch {
            dataCont.finish()
            errCont.finish()
            stdoutPumpTask?.cancel()
            stdoutPumpTask = nil
            stderrPumpTask?.cancel()
            stderrPumpTask = nil
            ArcherLog.gdb.error("Failed to launch \(executable, privacy: .public): \(error.localizedDescription, privacy: .public)")
            throw BackendError.launchFailed("\(executable): \(error.localizedDescription)")
        }
        ArcherLog.gdb.notice("Launched \(executable, privacy: .public) \(arguments.joined(separator: " "), privacy: .public) (pid \(proc.processIdentifier))")

        self.process = proc
        self.stdinPipe = inPipe
        self.stdoutPipe = outPipe
        self.stderrPipe = errPipe
    }

    /// Sends an MI3 command serialized in FIFO order with a safety timeout so GDB never deadlocks the UI.
    public func send(
        _ command: String,
        captureConsole: Bool = false,
        timeoutSeconds: Double = 15.0
    ) async throws -> MI3CommandResponse {
        // Wait until any previous in-flight command finishes
        while activeToken != nil {
            try await withCheckedThrowingContinuation { (waiter: CheckedContinuation<Void, Error>) in
                commandWaiters.append(waiter)
            }
        }

        guard let stdinPipe, process?.isRunning == true else {
            resumeNextWaiter()
            throw BackendError.notConnected
        }

        let token = nextToken
        nextToken &+= 1
        activeToken = token
        captureActiveConsole = captureConsole
        captureBuffer = ""

        let wireLine = "\(token)\(command)\n"

        // Safety timeout guard
        let timeoutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await self?.timeoutCommand(token: token, command: command)
        }

        defer {
            timeoutTask.cancel()
        }

        return try await withCheckedThrowingContinuation { continuation in
            activeContinuation = continuation
            if let data = wireLine.data(using: .utf8) {
                do {
                    self.logWire(direction: ">>>", line: "\(token)\(command)")
                    try stdinPipe.fileHandleForWriting.write(contentsOf: data)
                } catch {
                    ArcherLog.gdb.error("Writing \(command, privacy: .public) to gdb failed: \(error.localizedDescription, privacy: .public)")
                    self.finishActiveCommand(throwing: BackendError.protocolError("Write failed: \(error.localizedDescription)"))
                }
            } else {
                self.finishActiveCommand(throwing: BackendError.protocolError("Failed to UTF-8 encode command"))
            }
        }
    }

    public func sendInterruptSignal() {
        process?.interrupt()
    }

    public func stop() {
        stdoutPipe?.fileHandleForReading.readabilityHandler = nil
        stderrPipe?.fileHandleForReading.readabilityHandler = nil
        rawStdoutContinuation?.finish()
        rawStdoutContinuation = nil
        stdoutPumpTask?.cancel()
        stdoutPumpTask = nil
        stderrPumpTask?.cancel()
        stderrPumpTask = nil

        if let proc = process {
            proc.terminationHandler = nil
            if proc.isRunning, let data = "-gdb-exit\n".data(using: .utf8) {
                logWire(direction: ">>>", line: "-gdb-exit")
                try? stdinPipe?.fileHandleForWriting.write(contentsOf: data)
            }
            try? stdinPipe?.fileHandleForWriting.close()
            if proc.isRunning {
                proc.terminate()
            }
        }

        failAllPending(with: BackendError.cancelled)
        process = nil
        stdinPipe = nil
        stdoutPipe = nil
        stderrPipe = nil
        lineBuffer.removeAll(keepingCapacity: false)
    }

    private func handleStdoutData(_ data: Data) {
        lineBuffer.append(data)
        while let newlineIndex = lineBuffer.firstIndex(of: UInt8(ascii: "\n")) {
            let lineData = lineBuffer.subdata(in: lineBuffer.startIndex..<newlineIndex)
            lineBuffer.removeSubrange(lineBuffer.startIndex...newlineIndex)
            guard let line = String(data: lineData, encoding: .utf8) else { continue }
            let record = parser.parseLine(line)
            if record != .prompt {
                logWire(direction: "<<<", line: line)
            }
            dispatch(record)
        }
    }

    private func dispatch(_ record: MI3Record) {
        switch record {
        case .result(let token, let resultClass, let results):
            if let activeToken, token == activeToken {
                let captured = captureActiveConsole ? captureBuffer : ""
                let response = MI3CommandResponse(
                    resultClass: resultClass,
                    results: results,
                    capturedConsole: captured
                )
                finishActiveCommand(returning: response)
            } else {
                recordContinuation.yield(record)
            }
        case .consoleStream(let text), .targetStream(let text):
            // A captured command's output belongs to its caller (the QEMU Monitor panel, a
            // memory-map or symbol query...), not to the console. Monitor replies arrive on `@`
            // or `~` depending on the gdb version, so both are captured.
            if captureActiveConsole {
                captureBuffer.append(text)
            } else {
                recordContinuation.yield(record)
            }
        case .prompt:
            break
        default:
            recordContinuation.yield(record)
        }
    }

    private func timeoutCommand(token: UInt64, command: String) {
        guard activeToken == token else { return }
        ArcherLog.gdb.error("Timed out waiting for gdb to answer \(command, privacy: .public) (token \(token))")
        logWire(direction: "!!!", line: "Timed out waiting for token \(token): \(command)")
        finishActiveCommand(throwing: BackendError.commandFailed(
            command: command,
            message: "Timed out waiting for GDB/MI3 response"
        ))
    }

    private func finishActiveCommand(returning response: MI3CommandResponse) {
        let cont = activeContinuation
        activeContinuation = nil
        activeToken = nil
        captureActiveConsole = false
        captureBuffer = ""
        cont?.resume(returning: response)
        resumeNextWaiter()
    }

    private func finishActiveCommand(throwing error: Error) {
        let cont = activeContinuation
        activeContinuation = nil
        activeToken = nil
        captureActiveConsole = false
        captureBuffer = ""
        cont?.resume(throwing: error)
        resumeNextWaiter()
    }

    private func resumeNextWaiter() {
        if !commandWaiters.isEmpty {
            let next = commandWaiters.removeFirst()
            next.resume()
        }
    }

    /// Logs a wire line at `debug` on `ArcherLog.wire`, and with `--log-traffic` also to the
    /// Wire Log tab and, in order, to stdout.
    private func logWire(direction: String, line: String) {
        // The message is only built when debug logging is on, so this costs nothing otherwise.
        ArcherLog.wire.debug("[MI3 \(direction, privacy: .public)] \(line, privacy: .public)")
        guard logTraffic else { return }
        let clean = line.trimmingCharacters(in: .newlines)
        guard !clean.isEmpty else { return }
        recordContinuation.yield(.wireLog("\(MI3LogFormatter.tag(direction)) \(clean)\n"))
        let preview = clean.count > 4_000 ? String(clean.prefix(4_000)) + " … [truncated]" : clean
        let timestamp = Date()
        TerminalLogPrinter.print { MI3LogFormatter.formatWire(direction: direction, line: preview, timestamp: timestamp) }
    }

    private func emitLog(_ text: String) {
        let clean = text.trimmingCharacters(in: .newlines)
        guard !clean.isEmpty else { return }
        ArcherLog.gdb.info("gdb stderr: \(clean, privacy: .public)")
        if logTraffic {
            let timestamp = Date()
            TerminalLogPrinter.print { MI3LogFormatter.formatStderr(clean, timestamp: timestamp) }
        }
        recordContinuation.yield(.logStream("\(MI3LogFormatter.stderrTag) \(clean)\n"))
    }

    private func handleTermination(status: Int32) {
        if status == 0 {
            ArcherLog.gdb.notice("gdb exited with status 0")
        } else {
            ArcherLog.gdb.error("gdb exited with status \(status)")
        }
        failAllPending(with: BackendError.notConnected)
        recordContinuation.yield(.logStream("[gdb exited with status \(status)]\n"))
        recordContinuation.yield(.notifyAsync(token: nil, asyncClass: "gdb-exited", results: ["status": .string("\(status)")]))
        process = nil
    }

    private func failAllPending(with error: Error) {
        if let cont = activeContinuation {
            activeContinuation = nil
            activeToken = nil
            captureActiveConsole = false
            captureBuffer = ""
            cont.resume(throwing: error)
        }
        let waiters = commandWaiters
        commandWaiters.removeAll()
        for w in waiters {
            w.resume(throwing: error)
        }
    }
}
