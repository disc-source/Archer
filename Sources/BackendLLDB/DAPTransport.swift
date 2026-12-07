import Foundation
import os
import DebuggerCore

/// Sendable JSON AST for Debug Adapter Protocol (DAP) payloads.
public indirect enum DAPValue: Sendable, Equatable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([DAPValue])
    case object([String: DAPValue])

    public var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    public var intValue: Int? {
        switch self {
        case .int(let i): return i
        case .double(let d): return Int(d)
        case .string(let s): return Int(s)
        default: return nil
        }
    }

    public var boolValue: Bool? {
        if case .bool(let b) = self { return b }
        return nil
    }

    public var arrayValue: [DAPValue]? {
        if case .array(let a) = self { return a }
        return nil
    }

    public var objectValue: [String: DAPValue]? {
        if case .object(let o) = self { return o }
        return nil
    }

    public subscript(key: String) -> DAPValue? {
        objectValue?[key]
    }

    static func from(jsonObject: Any) -> DAPValue {
        if jsonObject is NSNull { return .null }
        if let num = jsonObject as? NSNumber {
            // Distinguish Bool from Int/Double in Objective-C bridged NSNumber
            if CFGetTypeID(num) == CFBooleanGetTypeID() {
                return .bool(num.boolValue)
            }
            if floor(num.doubleValue) == num.doubleValue && num.doubleValue >= Double(Int.min) && num.doubleValue <= Double(Int.max) {
                return .int(num.intValue)
            }
            return .double(num.doubleValue)
        }
        if let s = jsonObject as? String { return .string(s) }
        if let arr = jsonObject as? [Any] { return .array(arr.map(from(jsonObject:))) }
        if let dict = jsonObject as? [String: Any] {
            var out: [String: DAPValue] = [:]
            out.reserveCapacity(dict.count)
            for (k, v) in dict {
                out[k] = from(jsonObject: v)
            }
            return .object(out)
        }
        return .null
    }

    func toJSONObject() -> Any {
        switch self {
        case .null: return NSNull()
        case .bool(let b): return b
        case .int(let i): return i
        case .double(let d): return d
        case .string(let s): return s
        case .array(let arr): return arr.map { $0.toJSONObject() }
        case .object(let dict):
            var out: [String: Any] = [:]
            out.reserveCapacity(dict.count)
            for (k, v) in dict {
                out[k] = v.toJSONObject()
            }
            return out
        }
    }
}

public struct DAPResponse: Sendable {
    public let requestSeq: Int
    public let command: String
    public let success: Bool
    public let message: String?
    public let body: [String: DAPValue]

    public var errorMessage: String {
        if let fmt = body["error"]?["format"]?.stringValue, !fmt.isEmpty {
            return fmt
        }
        if let msg = message, !msg.isEmpty {
            return msg
        }
        return "DAP command '\(command)' failed"
    }
}

public struct DAPEvent: Sendable {
    public let event: String
    public let body: [String: DAPValue]
}

/// Manages an `lldb-dap` subprocess with Content-Length framed JSON-RPC over stdio
/// and concurrent request_seq multiplexing.
public actor DAPTransport {
    private var process: Process?
    private var stdinPipe: Pipe?
    private var stdoutPipe: Pipe?
    private var stderrPipe: Pipe?

    private var rawStdoutContinuation: AsyncStream<Data>.Continuation?
    private var stdoutPumpTask: Task<Void, Never>?
    private var stderrPumpTask: Task<Void, Never>?
    private var buffer = Data()

    private var nextSeq: Int = 1
    private var pendingRequests: [Int: CheckedContinuation<DAPResponse, Error>] = [:]
    private let logTraffic: Bool

    private let eventContinuation: AsyncStream<DAPEvent>.Continuation
    public nonisolated let events: AsyncStream<DAPEvent>

    /// `logTraffic` echoes DAP requests, responses and events to the wire log and stdout (`--log-traffic`).
    public init(logTraffic: Bool = false) {
        self.logTraffic = logTraffic
        var cont: AsyncStream<DAPEvent>.Continuation!
        self.events = AsyncStream<DAPEvent> { continuation in
            cont = continuation
        }
        self.eventContinuation = cont
    }

    public func start(executable: String, arguments: [String] = [], workingDirectory: String? = nil) throws {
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
                await self?.emitStderr(text)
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
            ArcherLog.lldb.error("Failed to launch \(executable, privacy: .public): \(error.localizedDescription, privacy: .public)")
            throw BackendError.launchFailed("\(executable): \(error.localizedDescription)")
        }
        ArcherLog.lldb.notice("Launched \(executable, privacy: .public) \(arguments.joined(separator: " "), privacy: .public) (pid \(proc.processIdentifier))")

        self.process = proc
        self.stdinPipe = inPipe
        self.stdoutPipe = outPipe
        self.stderrPipe = errPipe
    }

    public func sendRequest(
        _ command: String,
        arguments: [String: DAPValue]? = nil,
        timeoutSeconds: Double = 15.0
    ) async throws -> DAPResponse {
        guard let stdinPipe, process?.isRunning == true else {
            throw BackendError.notConnected
        }

        let seq = nextSeq
        nextSeq += 1

        var payload: [String: DAPValue] = [
            "seq": .int(seq),
            "type": .string("request"),
            "command": .string(command)
        ]
        if let arguments {
            payload["arguments"] = .object(arguments)
        }

        let jsonData = try JSONSerialization.data(withJSONObject: DAPValue.object(payload).toJSONObject(), options: [])
        let header = "Content-Length: \(jsonData.count)\r\n\r\n"
        var wire = Data(header.utf8)
        wire.append(jsonData)

        let timeoutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await self?.timeoutRequest(seq: seq, command: command)
        }
        defer { timeoutTask.cancel() }

        return try await withCheckedThrowingContinuation { continuation in
            pendingRequests[seq] = continuation
            if let text = String(data: jsonData, encoding: .utf8) {
                logWire(direction: ">>>", payload: text)
            }
            do {
                try stdinPipe.fileHandleForWriting.write(contentsOf: wire)
            } catch {
                ArcherLog.lldb.error("Writing DAP '\(command, privacy: .public)' (seq \(seq)) failed: \(error.localizedDescription, privacy: .public)")
                if let cont = pendingRequests.removeValue(forKey: seq) {
                    cont.resume(throwing: BackendError.protocolError("DAP write failed: \(error.localizedDescription)"))
                }
            }
        }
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
        buffer.removeAll(keepingCapacity: false)
    }

    // MARK: - Content-Length Framing & Dispatch

    private static let headerDelimiter = Data([13, 10, 13, 10]) // \r\n\r\n

    private func handleStdoutData(_ data: Data) {
        buffer.append(data)

        while true {
            guard let headerRange = buffer.range(of: Self.headerDelimiter) else {
                return
            }
            let headerData = buffer.subdata(in: buffer.startIndex..<headerRange.lowerBound)
            guard let headerStr = String(data: headerData, encoding: .utf8) else {
                ArcherLog.lldb.error("Dropped a DAP message whose header isn't UTF-8")
                buffer.removeSubrange(buffer.startIndex..<headerRange.upperBound)
                continue
            }

            var contentLength: Int?
            for line in headerStr.components(separatedBy: "\r\n") {
                let parts = line.split(separator: ":", maxSplits: 1)
                if parts.count == 2 && parts[0].trimmingCharacters(in: .whitespaces).lowercased() == "content-length" {
                    contentLength = Int(parts[1].trimmingCharacters(in: .whitespaces))
                }
            }

            guard let length = contentLength, length >= 0 else {
                ArcherLog.lldb.error("Dropped a DAP message with no usable Content-Length: \(headerStr, privacy: .public)")
                buffer.removeSubrange(buffer.startIndex..<headerRange.upperBound)
                continue
            }

            let bodyStart = headerRange.upperBound
            let bodyEnd = bodyStart + length
            guard buffer.count >= bodyEnd else {
                return // Wait for remaining body bytes
            }

            let bodyData = buffer.subdata(in: bodyStart..<bodyEnd)
            buffer.removeSubrange(buffer.startIndex..<bodyEnd)

            if let rawText = String(data: bodyData, encoding: .utf8) {
                logWire(direction: "<<<", payload: rawText)
            }

            guard let rawObj = try? JSONSerialization.jsonObject(with: bodyData, options: []),
                  let dict = DAPValue.from(jsonObject: rawObj).objectValue,
                  let msgType = dict["type"]?.stringValue
            else {
                ArcherLog.lldb.error("Dropped a DAP message that isn't a JSON object with a type (\(length) bytes)")
                continue
            }

            dispatch(type: msgType, message: dict)
        }
    }

    private func dispatch(type: String, message: [String: DAPValue]) {
        switch type {
        case "response":
            guard let reqSeq = message["request_seq"]?.intValue else { return }
            let command = message["command"]?.stringValue ?? ""
            let success = message["success"]?.boolValue ?? false
            let msg = message["message"]?.stringValue
            let body = message["body"]?.objectValue ?? [:]
            let response = DAPResponse(
                requestSeq: reqSeq,
                command: command,
                success: success,
                message: msg,
                body: body
            )
            if let cont = pendingRequests.removeValue(forKey: reqSeq) {
                cont.resume(returning: response)
            } else {
                ArcherLog.lldb.debug("Ignored a DAP '\(command, privacy: .public)' response for seq \(reqSeq), which nothing waits for (timed out?)")
            }

        case "event":
            let name = message["event"]?.stringValue ?? ""
            let body = message["body"]?.objectValue ?? [:]
            eventContinuation.yield(DAPEvent(event: name, body: body))

        default:
            break
        }
    }

    private func timeoutRequest(seq: Int, command: String) {
        guard let cont = pendingRequests.removeValue(forKey: seq) else { return }
        ArcherLog.lldb.error("Timed out waiting for lldb-dap to answer '\(command, privacy: .public)' (seq \(seq))")
        logWire(direction: "!!!", payload: "Timed out waiting for DAP '\(command)' (seq \(seq))")
        cont.resume(throwing: BackendError.commandFailed(
            command: command,
            message: "Timed out waiting for LLDB DAP response"
        ))
    }

    /// Logs a wire message at `debug` on `ArcherLog.wire`, and with `--log-traffic` also to
    /// the Wire Log tab and, in order, to stdout.
    private func logWire(direction: String, payload: String) {
        // The message is only built when debug logging is on, so this costs nothing otherwise.
        ArcherLog.wire.debug("[DAP \(direction, privacy: .public)] \(payload, privacy: .public)")
        guard logTraffic else { return }
        let clean = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        eventContinuation.yield(DAPEvent(event: "output", body: [
            "category": .string(Self.wireCategory),
            "output": .string("\(DAPLogFormatter.tag(direction)) \(clean)\n")
        ]))
        let preview = clean.count > 4_000 ? String(clean.prefix(4_000)) + " … [truncated]" : clean
        let timestamp = Date()
        TerminalLogPrinter.print { DAPLogFormatter.formatWire(direction: direction, payload: preview, timestamp: timestamp) }
    }

    /// Output category for lldb-dap's own stderr. DAP's `stderr` is the debugged program's.
    static let adapterStderrCategory = "archer-adapter-stderr"
    /// Output category for `--log-traffic` wire lines.
    static let wireCategory = "wire"

    private func emitStderr(_ text: String) {
        let clean = text.trimmingCharacters(in: .newlines)
        guard !clean.isEmpty else { return }
        ArcherLog.lldb.info("lldb-dap stderr: \(clean, privacy: .public)")
        if logTraffic {
            let timestamp = Date()
            TerminalLogPrinter.print { DAPLogFormatter.formatStderr(clean, timestamp: timestamp) }
        }
        eventContinuation.yield(DAPEvent(event: "output", body: [
            "category": .string(Self.adapterStderrCategory),
            "output": .string("\(DAPLogFormatter.stderrTag) \(clean)\n")
        ]))
    }

    private func handleTermination(status: Int32) {
        if status == 0 {
            ArcherLog.lldb.notice("lldb-dap exited with status 0")
        } else {
            ArcherLog.lldb.error("lldb-dap exited with status \(status)")
        }
        failAllPending(with: BackendError.notConnected)
        eventContinuation.yield(DAPEvent(event: "terminated", body: [
            "reason": .string("lldb-dap exited with status \(status)")
        ]))
        process = nil
    }

    private func failAllPending(with error: Error) {
        let pending = pendingRequests
        pendingRequests.removeAll()
        for (_, cont) in pending {
            cont.resume(throwing: error)
        }
    }
}
