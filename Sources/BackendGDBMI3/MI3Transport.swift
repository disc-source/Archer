import Foundation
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

/// Manages a GDB subprocess (local cross-GDB or SSH GDB) and multiplexes tokenized MI3 commands.
public actor MI3Transport {
    private var process: Process?
    private var stdinPipe: Pipe?
    private var stdoutPipe: Pipe?
    private var stderrPipe: Pipe?

    private var nextToken: UInt64 = 1
    private var pending: [UInt64: CheckedContinuation<MI3CommandResponse, Error>] = [:]
    private var captureTokens: Set<UInt64> = []
    private var captureBuffer: String = ""
    private var lineBuffer = Data()
    private let parser = MI3Parser()

    private let recordContinuation: AsyncStream<MI3Record>.Continuation
    public nonisolated let records: AsyncStream<MI3Record>

    public init() {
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

        outPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            Task { await self?.handleStdoutData(data) }
        }

        errPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            if let text = String(data: data, encoding: .utf8) {
                Task { await self?.emitLog(text) }
            }
        }

        proc.terminationHandler = { [weak self] terminated in
            Task { await self?.handleTermination(status: terminated.terminationStatus) }
        }

        do {
            try proc.run()
        } catch {
            throw BackendError.launchFailed("\(executable): \(error.localizedDescription)")
        }

        self.process = proc
        self.stdinPipe = inPipe
        self.stdoutPipe = outPipe
        self.stderrPipe = errPipe
    }

    public func send(_ command: String, captureConsole: Bool = false) async throws -> MI3CommandResponse {
        guard let stdinPipe, process?.isRunning == true else {
            throw BackendError.notConnected
        }

        let token = nextToken
        nextToken &+= 1
        let wireLine = "\(token)\(command)\n"
        if captureConsole {
            captureTokens.insert(token)
            captureBuffer = ""
        }

        return try await withCheckedThrowingContinuation { continuation in
            pending[token] = continuation
            if let data = wireLine.data(using: .utf8) {
                stdinPipe.fileHandleForWriting.write(data)
            } else {
                pending.removeValue(forKey: token)
                captureTokens.remove(token)
                continuation.resume(throwing: BackendError.protocolError("Failed to UTF-8 encode command"))
            }
        }
    }

    public func sendInterruptSignal() {
        process?.interrupt()
    }

    public func stop() {
        stdoutPipe?.fileHandleForReading.readabilityHandler = nil
        stderrPipe?.fileHandleForReading.readabilityHandler = nil

        if let proc = process, proc.isRunning {
            if let data = "-gdb-exit\n".data(using: .utf8) {
                try? stdinPipe?.fileHandleForWriting.write(contentsOf: data)
            }
            proc.terminate()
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
            dispatch(record)
        }
    }

    private func dispatch(_ record: MI3Record) {
        switch record {
        case .result(let token, let resultClass, let results):
            if let token, let cont = pending.removeValue(forKey: token) {
                let captured = captureTokens.remove(token) != nil ? captureBuffer : ""
                if captureTokens.isEmpty { captureBuffer = "" }
                cont.resume(returning: MI3CommandResponse(resultClass: resultClass, results: results, capturedConsole: captured))
            } else {
                recordContinuation.yield(record)
            }
        case .consoleStream(let text):
            if !captureTokens.isEmpty {
                captureBuffer.append(text)
            }
            recordContinuation.yield(record)
        case .prompt:
            break
        default:
            recordContinuation.yield(record)
        }
    }

    private func emitLog(_ text: String) {
        recordContinuation.yield(.logStream(text))
    }

    private func handleTermination(status: Int32) {
        failAllPending(with: BackendError.notConnected)
        recordContinuation.yield(.logStream("[gdb exited with status \(status)]\n"))
        process = nil
    }

    private func failAllPending(with error: Error) {
        let all = pending
        pending.removeAll()
        for (_, cont) in all {
            cont.resume(throwing: error)
        }
    }
}
