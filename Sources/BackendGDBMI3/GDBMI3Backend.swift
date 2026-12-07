import Foundation
import os
import DebuggerCore

/// Production GDB/MI3 backend tailored for QEMU, OSDev, embedded, and remote/cross GDB targets.
public actor GDBMI3Backend: DebuggerBackend {
    public nonisolated let id: String = "gdb-mi3"
    public nonisolated let displayName: String = "GDB/MI3 (Remote / Cross / QEMU)"
    public nonisolated let debuggerName: String = "GDB"
    public nonisolated let capabilities: BackendCapabilities

    /// What every instance offers; `--log-traffic` adds `.wireTrafficLog`.
    private static let baseCapabilities: BackendCapabilities = [
        .hardwareBreakpoints,
        .hardwareWatchpoints,
        .mixedDisassembly,
        .memoryWrite,
        .registerWrite,
        .setNextStatement,
        .rawConsole,
        .monitorCommands,
        .physicalMemoryRead,
        .dynamicArchSwitch,
        .symbolRelocation,
        .symbolTable
    ]

    static func capabilities(logTraffic: Bool) -> BackendCapabilities {
        logTraffic ? baseCapabilities.union(.wireTrafficLog) : baseCapabilities
    }

    public nonisolated let events: AsyncStream<DebugEvent>
    private let eventContinuation: AsyncStream<DebugEvent>.Continuation

    private let transport: MI3Transport
    private let logTraffic: Bool
    private var readerTask: Task<Void, Never>?
    private var registerNames: [String] = []
    private var currentArch: TargetArchitecture = .aarch64
    private var activeWatches: [String: String] = [:] // handle -> expression
    private var isConnected = false
    private var isConnecting = false
    private var isRemoteSession = false
    private var hasExited = false

    public static var descriptor: BackendDescriptor { descriptor(logTraffic: false) }

    /// `logTraffic` logs the MI3 wire traffic with gdb (the `--log-traffic` launch flag).
    public static func descriptor(logTraffic: Bool) -> BackendDescriptor {
        BackendDescriptor(
            id: "gdb-mi3",
            displayName: "GDB/MI3 (Remote / Cross / QEMU)",
            subtitle: "Connect to QEMU stubs, gdbserver, OpenOCD, or SSH GDB via MI3",
            capabilities: capabilities(logTraffic: logTraffic),
            iconName: "network",
            connectionFields: GDBConnectionSettings.fields,
            targetFiles: GDBConnectionSettings.targetFiles,
            logFormatter: MI3LogFormatter(),
            factory: { GDBMI3Backend(logTraffic: logTraffic) }
        )
    }

    public init(logTraffic: Bool = false) {
        self.logTraffic = logTraffic
        self.capabilities = Self.capabilities(logTraffic: logTraffic)
        self.transport = MI3Transport(logTraffic: logTraffic)
        var cont: AsyncStream<DebugEvent>.Continuation!
        self.events = AsyncStream<DebugEvent> { continuation in
            cont = continuation
        }
        self.eventContinuation = cont
    }

    // MARK: - Session Lifecycle

    public func testConnection(config target: TargetConnectionConfig) async -> ConnectionTestResult {
        let gdb = GDBConnectionSettings(target)
        var checks: [ConnectionTestCheck] = []
        let fm = FileManager.default

        if gdb.transport == .sshRemote {
            let trimmedSSH = gdb.sshTarget.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedSSH.isEmpty {
                checks.append(ConnectionTestCheck(label: "SSH Target", passed: false, detail: "Enter user@host for SSH remote GDB."))
                return ConnectionTestResult(success: false, summary: "SSH target is missing", checks: checks)
            }
            checks.append(ConnectionTestCheck(label: "SSH Target", passed: true, detail: trimmedSSH))
        } else {
            let bin = gdb.gdbBinaryPath.trimmingCharacters(in: .whitespacesAndNewlines)
            if bin.isEmpty || !fm.isExecutableFile(atPath: bin) {
                checks.append(ConnectionTestCheck(
                    label: "GDB Binary",
                    passed: false,
                    detail: "Not found or not executable: \(bin.isEmpty ? "(empty)" : bin)"
                ))
                return ConnectionTestResult(success: false, summary: "GDB binary not found", checks: checks)
            }
            checks.append(ConnectionTestCheck(label: "GDB Binary", passed: true, detail: bin))
        }

        if !gdb.symbolFilePath.isEmpty {
            let exists = fm.fileExists(atPath: gdb.symbolFilePath)
            checks.append(ConnectionTestCheck(
                label: "Symbol File",
                passed: exists,
                detail: exists ? gdb.symbolFilePath : "File not found: \(gdb.symbolFilePath)"
            ))
            if !exists {
                return ConnectionTestResult(success: false, summary: "Symbol file does not exist", checks: checks)
            }
        }

        if let cwdCheck = target.workingDirectoryCheck() {
            checks.append(cwdCheck)
            if !cwdCheck.passed {
                return ConnectionTestResult(success: false, summary: "Working directory is not usable", checks: checks)
            }
        }

        let probe: MI3Transport
        do {
            probe = try await startProbe(gdb: gdb, target: target)
        } catch {
            checks.append(ConnectionTestCheck(label: "GDB/MI3 Handshake", passed: false, detail: error.localizedDescription))
            return ConnectionTestResult(success: false, summary: "Failed to launch GDB", checks: checks)
        }

        do {
            let verResp = try await probe.send("-gdb-version", captureConsole: true)
            let firstVerLine = verResp.capturedConsole
                .components(separatedBy: .newlines)
                .first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) ?? "GDB/MI3 responded"
            checks.append(ConnectionTestCheck(label: "GDB/MI3 Handshake", passed: true, detail: firstVerLine))

            if target.architecture != .unknown {
                let archResp = try await probe.send("-gdb-set architecture \(target.architecture.rawValue)")
                if archResp.isError {
                    checks.append(ConnectionTestCheck(label: "Architecture (\(target.architecture.displayName))", passed: false, detail: archResp.errorMessage))
                    await closeProbe(probe)
                    return ConnectionTestResult(success: false, summary: "GDB does not support \(target.architecture.displayName)", checks: checks)
                }
                checks.append(ConnectionTestCheck(label: "Architecture", passed: true, detail: target.architecture.displayName))
            }

            if Self.probesRemote(gdb) {
                let mode = gdb.useExtendedRemote ? "extended-remote" : "remote"
                let targetResp = try await probe.send("-target-select \(mode) \(gdb.host):\(gdb.port)")
                if targetResp.isError {
                    checks.append(ConnectionTestCheck(
                        label: "Remote Target (\(gdb.host):\(gdb.port))",
                        passed: false,
                        detail: targetResp.errorMessage
                    ))
                    await closeProbe(probe)
                    return ConnectionTestResult(success: false, summary: "Remote target unreachable", checks: checks)
                }

                var pcDetail = "Connected via \(mode) to \(gdb.host):\(gdb.port)"
                if let frameResp = await probeTolerated(probe, "-stack-list-frames 0 0"),
                   let addr = frameResp.results["stack"]?.namedListValue?.first?.1["addr"]?.stringValue {
                    pcDetail += " (PC: \(addr))"
                }
                checks.append(ConnectionTestCheck(label: "Remote Target", passed: true, detail: pcDetail))
            }

            await closeProbe(probe)
            return ConnectionTestResult(success: true, summary: "Connection test succeeded", checks: checks)
        } catch {
            await closeProbe(probe)
            checks.append(ConnectionTestCheck(label: "GDB/MI3 Probe", passed: false, detail: error.localizedDescription))
            return ConnectionTestResult(success: false, summary: "Connection test failed", checks: checks)
        }
    }

    /// Asks the stub for the target's executable and working directory (`info proc`), then
    /// leaves with `-target-disconnect` so the target keeps its state: QEMU stays paused (a
    /// detach would resume it). A `gdbserver --once` target still exits when the probe leaves.
    public func fetchConnectionDetails(config target: TargetConnectionConfig) async -> ConnectionDetailsResult {
        let gdb = GDBConnectionSettings(target)
        var checks: [ConnectionTestCheck] = []
        func failed(_ summary: String) -> ConnectionDetailsResult {
            ConnectionDetailsResult(updates: [:], report: ConnectionTestResult(success: false, summary: summary, checks: checks))
        }

        guard Self.probesRemote(gdb), !gdb.host.trimmingCharacters(in: .whitespaces).isEmpty, gdb.port > 0 else {
            checks.append(ConnectionTestCheck(label: "Remote Target", passed: false, detail: "Enter the stub's host and port."))
            return failed("No remote target to query")
        }

        let probe: MI3Transport
        do {
            probe = try await startProbe(gdb: gdb, target: target)
        } catch {
            checks.append(ConnectionTestCheck(label: "GDB", passed: false, detail: error.localizedDescription))
            return failed("Failed to launch GDB")
        }

        let address = "\(gdb.host):\(gdb.port)"
        let mode = gdb.useExtendedRemote ? "extended-remote" : "remote"
        var exe: String?
        var cwd: String?
        do {
            let targetResp = try await probe.send("-target-select \(mode) \(address)")
            if targetResp.isError {
                await closeProbe(probe)
                checks.append(ConnectionTestCheck(label: "Remote Target (\(address))", passed: false, detail: targetResp.errorMessage))
                return failed("Remote target unreachable")
            }
            checks.append(ConnectionTestCheck(label: "Remote Target", passed: true, detail: "Connected via \(mode) to \(address); left with disconnect"))

            if let resp = await probeTolerated(probe, "-interpreter-exec console \"info proc\"", captureConsole: true) {
                (exe, cwd) = Self.parseInfoProc(resp.capturedConsole)
            }
            if exe == nil, let resp = await probeTolerated(probe, "-interpreter-exec console \"info files\"", captureConsole: true) {
                exe = Self.parseInfoFiles(resp.capturedConsole)
            }
        } catch {
            await closeProbe(probe)
            checks.append(ConnectionTestCheck(label: "GDB/MI3 Probe", passed: false, detail: error.localizedDescription))
            return failed("Fetching target details failed")
        }
        await closeProbe(probe)

        if exe == nil && cwd == nil {
            checks.append(ConnectionTestCheck(
                label: "Target Details",
                passed: true,
                detail: "The stub reported no process information (normal for QEMU and bare-metal stubs)."
            ))
            return ConnectionDetailsResult(
                updates: [:],
                report: ConnectionTestResult(success: true, summary: "No target details available", checks: checks)
            )
        }

        var updates: [String: ConnectionValue] = [:]
        let fm = FileManager.default
        func consider(_ path: String?, label: String, key: String, directory: Bool) {
            guard let path else {
                checks.append(ConnectionTestCheck(label: label, passed: false, detail: "Not reported by the stub"))
                return
            }
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue == directory {
                updates[key] = .string(path)
                checks.append(ConnectionTestCheck(label: label, passed: true, detail: path))
            } else {
                checks.append(ConnectionTestCheck(label: label, passed: false, detail: "\(path) (not found on this Mac, not applied)"))
            }
        }
        consider(exe, label: "Executable → Symbol File", key: GDBConnectionSettings.Field.symbolFilePath.key, directory: false)
        consider(cwd, label: "Working Directory", key: TargetConnectionConfig.CommonKey.workingDirectory, directory: true)

        let summary = updates.isEmpty ? "Target details found, none usable on this Mac" : "Filled \(updates.count) setting(s) from the target"
        return ConnectionDetailsResult(updates: updates, report: ConnectionTestResult(success: true, summary: summary, checks: checks))
    }

    // MARK: - Probe

    /// Whether a probe should connect to host:port (always for TCP; for SSH only when set).
    private static func probesRemote(_ gdb: GDBConnectionSettings) -> Bool {
        gdb.transport == .remoteTCP || (gdb.transport == .sshRemote && !gdb.host.isEmpty && gdb.port > 0)
    }

    /// Starts a throwaway gdb (local or over SSH) for a test or details fetch.
    private func startProbe(gdb: GDBConnectionSettings, target: TargetConnectionConfig) async throws -> MI3Transport {
        let probe = MI3Transport(logTraffic: logTraffic)
        let executable: String
        let args: [String]
        if gdb.transport == .sshRemote {
            executable = "/usr/bin/ssh"
            args = ["-o", "BatchMode=yes", "-o", "ConnectTimeout=5", gdb.sshTarget, gdb.gdbBinaryPath, "--interpreter=mi3", "--quiet", "--nx"]
        } else {
            executable = gdb.gdbBinaryPath
            args = ["--interpreter=mi3", "--quiet", "--nx"]
        }
        try await probe.start(
            executable: executable,
            arguments: args,
            workingDirectory: target.effectiveWorkingDirectory
        )
        await probeTolerated(probe, "-gdb-set pagination off")
        await probeTolerated(probe, "-gdb-set confirm off")
        await probeTolerated(probe, "-gdb-set debuginfod enabled off")
        await probeTolerated(probe, "-gdb-set remotetimeout 4")
        return probe
    }

    /// Sends `command` to a probe, whose failure the caller tolerates: a transport error or an
    /// MI `^error` is logged at `debug` and nil returned.
    @discardableResult
    private func probeTolerated(_ probe: MI3Transport, _ command: String, captureConsole: Bool = false) async -> MI3CommandResponse? {
        await tolerate(command) {
            let resp = try await probe.send(command, captureConsole: captureConsole)
            if resp.isError {
                throw BackendError.commandFailed(command: command, message: resp.errorMessage)
            }
            return resp
        }
    }

    /// Leaves the target with `-target-disconnect` (no `D` packet, so QEMU stays paused and a
    /// gdbserver inferior is kept) and stops gdb. Never detaches: detaching resumes QEMU.
    private func closeProbe(_ probe: MI3Transport) async {
        await probeTolerated(probe, "-target-disconnect")
        await probe.stop()
    }

    /// `exe = '/path'` and `cwd = '/path'` from `info proc`; a `target:` prefix is dropped.
    static func parseInfoProc(_ text: String) -> (exe: String?, cwd: String?) {
        var exe: String?
        var cwd: String?
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let value = quotedValue(trimmed, prefix: "exe = ") { exe = value }
            if let value = quotedValue(trimmed, prefix: "cwd = ") { cwd = value }
        }
        return (exe, cwd)
    }

    /// The object file from `info files` (`Symbols from "/path".`); a `target:` prefix is dropped.
    static func parseInfoFiles(_ text: String) -> String? {
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("Symbols from \""),
                  let close = trimmed.lastIndex(of: "\""),
                  close > trimmed.index(trimmed.startIndex, offsetBy: 13) else { continue }
            let start = trimmed.index(trimmed.startIndex, offsetBy: 14)
            return stripTargetPrefix(String(trimmed[start..<close]))
        }
        return nil
    }

    private static func quotedValue(_ line: String, prefix: String) -> String? {
        guard line.hasPrefix(prefix) else { return nil }
        var value = String(line.dropFirst(prefix.count))
        if value.count >= 2, let first = value.first, first == value.last, first == "'" || first == "\"" {
            value = String(value.dropFirst().dropLast())
        }
        value = stripTargetPrefix(value)
        return value.isEmpty ? nil : value
    }

    private static func stripTargetPrefix(_ path: String) -> String {
        path.hasPrefix("target:") ? String(path.dropFirst("target:".count)) : path
    }

    public func connect(config target: TargetConnectionConfig) async throws -> SessionInfo {
        let gdb = GDBConnectionSettings(target)
        let executable: String
        let args: [String]

        switch gdb.transport {
        case .sshRemote:
            executable = "/usr/bin/ssh"
            args = [gdb.sshTarget, gdb.gdbBinaryPath, "--interpreter=mi3", "--quiet", "--nx"]
        default:
            executable = gdb.gdbBinaryPath
            args = ["--interpreter=mi3", "--quiet", "--nx"]
        }

        try target.requireUsableWorkingDirectory()

        isConnecting = true
        hasExited = false
        defer { isConnecting = false }

        try await transport.start(
            executable: executable,
            arguments: args,
            workingDirectory: target.effectiveWorkingDirectory
        )

        startRecordPump()
        isConnected = true
        isRemoteSession = true
        currentArch = target.architecture

        // Prevent GDB from hanging on interactive debuginfod prompts or pagination
        // (older gdbs have no debuginfod setting, hence tolerated).
        await runTolerated("-gdb-set pagination off")
        await runTolerated("-gdb-set confirm off")
        await runTolerated("-gdb-set debuginfod enabled off")

        if target.architecture != .unknown {
            await runTolerated("-gdb-set architecture \(target.architecture.rawValue)", level: .default)
        }

        // Always, not only for an x86 architecture setting: with `auto` (or a wrong one) the
        // target can still turn out x86, e.g. QEMU, and gdb's own default is AT&T while the
        // workspace shows the configured syntax. The flavor is global, so it holds whatever
        // architecture is detected later. A gdb built without x86 support has no such setting.
        let isX86 = [.x86_64, .x86_32, .x86_16].contains(target.architecture)
        await runTolerated("-gdb-set disassembly-flavor \(target.disassemblySyntax.rawValue)",
                           level: isX86 ? .default : .debug)

        if !gdb.symbolFilePath.isEmpty {
            try await loadSymbols(path: gdb.symbolFilePath, textOffset: gdb.symbolTextOffset)
        }

        switch gdb.transport {
        case .remoteTCP:
            let mode = gdb.useExtendedRemote ? "extended-remote" : "remote"
            _ = try await runMI("-target-select \(mode) \(gdb.host):\(gdb.port)")
        case .sshRemote:
            // host:port is resolved on the SSH machine. As over TCP, an unreachable stub fails the
            // connect rather than leaving gdb attached to nothing; an empty host skips the stub.
            if !gdb.host.isEmpty && gdb.port > 0 {
                let mode = gdb.useExtendedRemote ? "extended-remote" : "remote"
                _ = try await runMI("-target-select \(mode) \(gdb.host):\(gdb.port)")
            }
        }

        try await refreshRegisterNames()

        let frames = await tolerate("Fetching the initial frame") {
            try await fetchStackFrames(threadID: nil, range: 0..<1)
        } ?? []
        let initialPC = frames.first?.address
        let title: String
        if !gdb.symbolFilePath.isEmpty {
            title = (gdb.symbolFilePath as NSString).lastPathComponent + " (\(gdb.host):\(gdb.port))"
        } else {
            title = "Remote \(gdb.host):\(gdb.port)"
        }

        let info = SessionInfo(
            backendID: id,
            targetTitle: title,
            architecture: currentArch,
            initialPC: initialPC,
            isRemote: true
        )
        ArcherLog.gdb.notice("Connected to \(title, privacy: .public) (\(self.currentArch.displayName, privacy: .public))")
        eventContinuation.yield(.connected(info))
        return info
    }

    public func disconnect(killTarget: Bool) async throws {
        ArcherLog.gdb.notice("Disconnecting (killTarget: \(killTarget))")
        if isConnected && !hasExited {
            // Failures here leave the target running, or killed, against the user's choice.
            if killTarget {
                await runTolerated("-interpreter-exec console \"kill\"", level: .error, timeoutSeconds: 1.5)
            } else if isRemoteSession {
                // Use -target-disconnect so remote targets (QEMU) remain paused instead of resuming
                if await runTolerated("-target-disconnect", level: .default, timeoutSeconds: 1.5) == nil {
                    await runTolerated("-target-detach", level: .error, timeoutSeconds: 1.5)
                }
            } else {
                await runTolerated("-target-detach", level: .error, timeoutSeconds: 1.5)
            }
        }
        readerTask?.cancel()
        readerTask = nil
        await transport.stop()
        isConnected = false
        isRemoteSession = false
        hasExited = false
        registerNames.removeAll()
        activeWatches.removeAll()
        eventContinuation.yield(.disconnected(reason: "Disconnected"))
    }

    public func loadSymbols(path: String, textOffset: Address?) async throws {
        let escaped = escapeMI(path)
        if let offset = textOffset {
            _ = try await runMI("-interpreter-exec console \"add-symbol-file \\\"\(escaped)\\\" \(offset.shortHex)\"")
        } else {
            _ = try await runMI("-file-exec-and-symbols \"\(escaped)\"")
        }
        let name = (path as NSString).lastPathComponent
        eventContinuation.yield(.symbolsLoaded(SymbolModule(name: name, path: path, baseAddress: textOffset, hasDebugSymbols: true)))
    }

    public func setArchitecture(_ arch: TargetArchitecture) async throws {
        guard arch != .unknown else { return }
        _ = try await runMI("-gdb-set architecture \(arch.rawValue)")
        currentArch = arch
        try await refreshRegisterNames()
    }

    public func setDisassemblySyntax(_ syntax: DisassemblySyntax) async throws {
        await runTolerated("-gdb-set disassembly-flavor \(syntax.rawValue)", level: .default)
    }

    // MARK: - Execution Control

    public func continueExecution() async throws {
        _ = try await runMI("-exec-continue")
    }

    public func interrupt() async throws {
        await transport.sendInterruptSignal()
        // Often fails with "already stopped" once the signal has done the job.
        await runTolerated("-exec-interrupt")
    }

    public func stepOver(granularity: StepGranularity) async throws {
        switch granularity {
        case .sourceLine:
            _ = try await runMI("-exec-next")
        case .instruction:
            _ = try await runMI("-exec-next-instruction")
        }
    }

    public func stepInto(granularity: StepGranularity) async throws {
        switch granularity {
        case .sourceLine:
            _ = try await runMI("-exec-step")
        case .instruction:
            _ = try await runMI("-exec-step-instruction")
        }
    }

    public func stepOut() async throws {
        _ = try await runMI("-exec-finish")
    }

    public func runToAddress(_ address: Address) async throws {
        _ = try await runMI("-break-insert -t *\(address.shortHex)")
        _ = try await runMI("-exec-continue")
    }

    public func setProgramCounter(_ address: Address) async throws {
        let pcReg = currentArch.programCounterRegister
        _ = try await runMI("-gdb-set $\(pcReg)=\(address.shortHex)")
    }

    // MARK: - Breakpoints & Watchpoints

    public func addBreakpoint(_ spec: BreakpointSpec) async throws -> Breakpoint {
        switch spec.kind {
        case .watchWrite, .watchRead, .watchAccess:
            let flag: String
            switch spec.kind {
            case .watchWrite: flag = ""
            case .watchRead: flag = "-r "
            case .watchAccess: flag = "-a "
            default: flag = ""
            }
            let resp = try await runMI("-break-watch \(flag)\(spec.location)")
            let wpt = resp.results["wpt"]?.tupleValue ?? resp.results["hw-rwpt"]?.tupleValue ?? resp.results["hw-awpt"]?.tupleValue
            let num = wpt?["number"]?.stringValue ?? UUID().uuidString
            return Breakpoint(
                id: num,
                kind: spec.kind,
                originalLocation: spec.location,
                enabled: true,
                condition: spec.condition
            )

        case .software, .hardware, .logpoint:
            var flags: [String] = []
            if spec.kind == .hardware { flags.append("-h") }
            if spec.temporary { flags.append("-t") }
            if let cond = spec.condition, !cond.isEmpty {
                flags.append("-c \"\(escapeMI(cond))\"")
            }
            let flagStr = flags.isEmpty ? "" : flags.joined(separator: " ") + " "
            let locArg = spec.location.contains(" ") ? "\"\(escapeMI(spec.location))\"" : spec.location
            let resp = try await runMI("-break-insert \(flagStr)\(locArg)")
            guard let bkptTuple = resp.results["bkpt"]?.tupleValue else {
                throw BackendError.protocolError("Missing bkpt tuple in -break-insert response")
            }
            var bp = parseBreakpointTuple(bkptTuple, overrideKind: spec.kind, logMessage: spec.logMessage)
            if spec.kind == .logpoint, let msg = spec.logMessage {
                let escaped = escapeMI(msg)
                let commands = "-break-commands \(bp.id) \"printf \\\"\(escaped)\\\\n\\\"\" \"continue\""
                // On failure (logged as an error) the logpoint is a plain breakpoint and stops the target.
                await runTolerated(commands, level: .error)
                bp.logMessage = msg
            }
            return bp
        }
    }

    public func removeBreakpoint(id: String) async throws {
        _ = try await runMI("-break-delete \(id)")
    }

    public func setBreakpointEnabled(id: String, enabled: Bool) async throws {
        _ = try await runMI(enabled ? "-break-enable \(id)" : "-break-disable \(id)")
    }

    public func setBreakpointCondition(id: String, condition: String?) async throws {
        let expr = condition ?? ""
        _ = try await runMI("-break-condition \(id) \(expr)")
    }

    public func listBreakpoints() async throws -> [Breakpoint] {
        let resp = try await runMI("-break-list")
        guard let body = resp.results["BreakpointTable"]?["body"] else { return [] }
        var out: [Breakpoint] = []
        if let named = body.namedListValue {
            for (_, value) in named {
                if let tuple = value.tupleValue {
                    out.append(parseBreakpointTuple(tuple))
                }
            }
        }
        return out
    }

    // MARK: - Threads, Stack, Registers

    public func fetchThreads() async throws -> [ThreadInfo] {
        let resp = try await runMI("-thread-info")
        let currentID = resp.results["current-thread-id"]?.stringValue
        guard let list = resp.results["threads"]?.listValue else { return [] }

        return list.compactMap { entry -> ThreadInfo? in
            guard let t = entry.tupleValue, let id = t["id"]?.stringValue else { return nil }
            let targetID = t["target-id"]?.stringValue ?? "CPU \(id)"
            let name = t["name"]?.stringValue ?? targetID
            let state = t["state"]?.stringValue ?? "stopped"
            let core = t["core"]?.stringValue
            let frame = t["frame"]?.tupleValue
            let pc = frame?["addr"]?.stringValue.flatMap(Address.init(hexString:))
            let fn = frame?["func"]?.stringValue
            return ThreadInfo(
                id: id,
                name: name,
                targetID: targetID,
                state: state,
                core: core,
                pc: pc,
                functionName: fn,
                isCurrent: id == currentID
            )
        }
    }

    public func selectThread(id: String) async throws {
        _ = try await runMI("-thread-select \(id)")
    }

    public func fetchStackFrames(threadID: String?, range: Range<Int>) async throws -> [StackFrame] {
        let threadFlag = threadID.map { "--thread \($0) " } ?? ""
        let low = range.lowerBound
        let high = max(low, range.upperBound - 1)
        let resp = try await runMI("-stack-list-frames \(threadFlag)\(low) \(high)")

        guard let stack = resp.results["stack"]?.namedListValue else { return [] }
        return stack.compactMap { (_, val) -> StackFrame? in
            guard let t = val.tupleValue,
                  let levelStr = t["level"]?.stringValue, let level = Int(levelStr),
                  let addrStr = t["addr"]?.stringValue, let addr = Address(hexString: addrStr)
            else { return nil }

            let fn = t["func"]?.stringValue ?? "??"
            let file = t["file"]?.stringValue
            let full = t["fullname"]?.stringValue ?? file
            let line = t["line"]?.stringValue.flatMap(Int.init)
            let loc = (file != nil && line != nil) ? SourceLocation(file: file!, fullPath: full, line: line!) : nil
            let arch = t["arch"]?.stringValue.map(TargetArchitecture.fromGDBString)
            return StackFrame(level: level, address: addr, functionName: fn, location: loc, architecture: arch)
        }
    }

    public func fetchRegisters(threadID: String?, frameIndex: Int) async throws -> [RegisterValue] {
        if registerNames.isEmpty {
            try await refreshRegisterNames()
        }
        let scope = try await buildThreadFrameOptions(threadID: threadID, frameIndex: frameIndex)
        let resp = try await runMI("-data-list-register-values \(scope)x")
        guard let values = resp.results["register-values"]?.listValue else { return [] }

        var out: [RegisterValue] = []
        for entry in values {
            guard let tuple = entry.tupleValue,
                  let numStr = tuple["number"]?.stringValue, let num = Int(numStr),
                  let valStr = tuple["value"]?.stringValue,
                  num >= 0, num < registerNames.count
            else { continue }

            let name = registerNames[num]
            guard !name.isEmpty else { continue }
            let group = RegisterClassifier.classify(name: name, architecture: currentArch)
            out.append(RegisterValue(number: num, name: name, rawHex: valStr, group: group))
        }
        return out
    }

    public func writeRegister(name: String, hexValue: String) async throws {
        _ = try await runMI("-gdb-set $\(name)=\(hexValue)")
    }

    // MARK: - Disassembly

    public func disassemble(range: DisassemblyRange, mode: DisassemblyMode) async throws -> [DisassemblyItem] {
        // Always query mode 5 first so instructions retain sourceLine metadata for Source<->Disasm sync,
        // and fall back cleanly to mode 2 (pure asm + opcodes) if no DWARF info or unmapped prefix exists.
        switch range {
        case .aroundAddress(let addr, let before, let after):
            let isFixedWidth = (currentArch == .aarch64 || currentArch == .arm32 || currentArch == .riscv64)
            let alignedBefore = isFixedWidth ? (before & ~3) : 0
            let start = (alignedBefore > 0 && addr.rawValue > alignedBefore)
                ? Address((addr.rawValue - alignedBefore) & ~3)
                : addr
            let end = Address(addr.rawValue &+ after)

            if let items = await tolerate("Disassembling \(start.shortHex)-\(end.shortHex) with source", {
                try await queryDisassembly(start: start, end: end, mode: mode, miMode: 5)
            }), !items.isEmpty {
                return items
            }
            if start != addr,
               let items = await tolerate("Disassembling \(addr.shortHex)-\(end.shortHex) with source", {
                   try await queryDisassembly(start: addr, end: end, mode: mode, miMode: 5)
               }), !items.isEmpty {
                return items
            }
            if let items = await tolerate("Disassembling \(addr.shortHex)-\(end.shortHex)", {
                try await queryDisassembly(start: addr, end: end, mode: mode, miMode: 2)
            }), !items.isEmpty {
                return items
            }
            return try await queryDisassembly(start: addr, end: Address(addr.rawValue &+ 64), mode: mode, miMode: 2)

        case .addressRange(let start, let end):
            if let items = await tolerate("Disassembling \(start.shortHex)-\(end.shortHex) with source", {
                try await queryDisassembly(start: start, end: end, mode: mode, miMode: 5)
            }), !items.isEmpty {
                return items
            }
            return try await queryDisassembly(start: start, end: end, mode: mode, miMode: 2)

        case .sourceFile(let path, let line, let limit):
            let candidates = [path, (path as NSString).lastPathComponent].filter { !$0.isEmpty }
            var tried = Set<String>()
            for candidate in candidates where tried.insert(candidate).inserted {
                let escaped = escapeMI(candidate)
                if let resp = await runTolerated("-data-disassemble -f \"\(escaped)\" -l \(max(1, line)) -n \(limit) -- 5") {
                    let items = parseDisassemblyResponse(resp, mode: mode)
                    if !items.isEmpty { return items }
                }
                if let resp = await runTolerated("-data-disassemble -f \"\(escaped)\" -l \(max(1, line)) -n \(limit) -- 2") {
                    let items = parseDisassemblyResponse(resp, mode: mode)
                    if !items.isEmpty { return items }
                }
            }
            return []
        }
    }

    private func queryDisassembly(
        start: Address,
        end: Address,
        mode: DisassemblyMode,
        miMode: Int
    ) async throws -> [DisassemblyItem] {
        let cmd = "-data-disassemble -s \(start.shortHex) -e \(end.shortHex) -- \(miMode)"
        let resp = try await runMI(cmd)
        return parseDisassemblyResponse(resp, mode: mode)
    }

    private func parseDisassemblyResponse(_ resp: MI3CommandResponse, mode: DisassemblyMode) -> [DisassemblyItem] {
        guard let insnsVal = resp.results["asm_insns"] else { return [] }

        if let named = insnsVal.namedListValue {
            var items: [DisassemblyItem] = []
            for (key, groupVal) in named {
                guard let group = groupVal.tupleValue else { continue }
                if key.isEmpty, group["address"] != nil {
                    if let ins = parseInstructionTuple(group) {
                        items.append(DisassemblyItem(instruction: ins))
                    }
                    continue
                }
                let file = group["fullname"]?.stringValue ?? group["file"]?.stringValue ?? ""
                let line = group["line"]?.stringValue.flatMap(Int.init) ?? 0
                if mode == .mixedSourceAndAssembly && !file.isEmpty && line > 0 {
                    items.append(DisassemblyItem(sourceFile: file, line: line))
                }
                if let subList = group["line_asm_insn"]?.listValue {
                    for sub in subList {
                        if let t = sub.tupleValue, let ins = parseInstructionTuple(t, sourceFile: file.isEmpty ? nil : file, sourceLine: line > 0 ? line : nil) {
                            items.append(DisassemblyItem(instruction: ins))
                        }
                    }
                }
            }
            return items
        } else if let flat = insnsVal.listValue {
            return flat.compactMap { entry in
                guard let t = entry.tupleValue, let ins = parseInstructionTuple(t) else { return nil }
                return DisassemblyItem(instruction: ins)
            }
        }
        return []
    }

    // MARK: - Memory & Regions (Virtual + QEMU Physical)

    public func readMemory(address: Address, count: Int, space: MemorySpace) async throws -> MemoryChunk {
        switch space {
        case .virtual:
            let resp = try await runMI("-data-read-memory-bytes \(address.shortHex) \(count)")
            guard let list = resp.results["memory"]?.listValue,
                  let first = list.first?.tupleValue,
                  let hexContents = first["contents"]?.stringValue
            else {
                return MemoryChunk(address: address, space: .virtual, bytes: Data(repeating: 0, count: count), unreadableOffsets: Set(0..<count))
            }
            let bytes = decodeHexBytes(hexContents)
            return MemoryChunk(address: address, space: .virtual, bytes: bytes)

        case .physical:
            let raw = try await executeMonitorCommand("xp/\(count)xb \(address.shortHex)")
            let parsed = parseQEMUPhysicalDump(raw, expectedCount: count)
            return MemoryChunk(address: address, space: .physical, bytes: parsed)
        }
    }

    public func writeMemory(address: Address, bytes: Data) async throws {
        let hex = bytes.map { String(format: "%02x", $0) }.joined()
        _ = try await runMI("-data-write-memory-bytes \(address.shortHex) \"\(hex)\"")
    }

    public func fetchMemoryRegions() async throws -> [MemoryRegion] {
        var regions: [MemoryRegion] = []

        // 1. Live OS virtual memory mappings (Linux / gdbserver)
        if let procMaps = await tolerate("info proc mappings", { try await executeConsoleCommand("info proc mappings") }) {
            regions.append(contentsOf: Self.parseInfoProcMappings(procMaps))
        }

        // 2. QEMU MMU page tables (bare-metal / OSDev kernels)
        if let qemuMem = await tolerate("monitor info mem", { try await executeMonitorCommand("info mem") }) {
            regions.append(contentsOf: Self.parseQEMUInfoMem(qemuMem))
        }

        // 3. ELF / Target sections (always works even before MMU or on bare-metal ELFs)
        if regions.isEmpty, let infoFiles = await tolerate("info files", { try await executeConsoleCommand("info files") }) {
            regions.append(contentsOf: Self.parseInfoFilesRegions(infoFiles))
        }

        return regions
    }

    // MARK: - Variables & Expressions

    public func fetchLocals(threadID: String?, frameIndex: Int) async throws -> [VariableNode] {
        let scope = try await buildThreadFrameOptions(threadID: threadID, frameIndex: frameIndex)
        let resp = try await runMI("-stack-list-variables \(scope)--simple-values")
        guard let list = resp.results["variables"]?.listValue else { return [] }
        return list.compactMap { entry -> VariableNode? in
            guard let t = entry.tupleValue, let name = t["name"]?.stringValue else { return nil }
            let typeName = t["type"]?.stringValue ?? "auto"
            let value = t["value"]?.stringValue ?? "{...}"
            let isStructLike = value == "{...}" || typeName.contains("*") || typeName.contains("struct")
            return VariableNode(
                id: "local:\(frameIndex):\(name)",
                name: name,
                expression: name,
                typeName: typeName,
                value: value,
                childCount: isStructLike ? 1 : 0
            )
        }
    }

    public func createWatch(expression: String, frameIndex: Int) async throws -> VariableNode {
        let escaped = escapeMI(expression)
        let resp = try await runMI("-var-create - * \"\(escaped)\"")
        let handle = resp.results["name"]?.stringValue ?? "var_\(UUID().uuidString.prefix(6))"
        let value = resp.results["value"]?.stringValue ?? ""
        let typeName = resp.results["type"]?.stringValue ?? ""
        let numChild = resp.results["numchild"]?.stringValue.flatMap(Int.init) ?? 0
        activeWatches[handle] = expression
        return VariableNode(id: handle, name: expression, expression: expression, typeName: typeName, value: value, childCount: numChild)
    }

    public func expandVariable(id: String) async throws -> [VariableNode] {
        let varHandle: String
        if id.hasPrefix("local:") {
            let expr = id.split(separator: ":", maxSplits: 2).last.map(String.init) ?? id
            let created = try await createWatch(expression: expr, frameIndex: 0)
            varHandle = created.id
        } else {
            varHandle = id
        }

        let resp = try await runMI("-var-list-children --all-values \"\(escapeMI(varHandle))\"")
        guard let children = resp.results["children"]?.namedListValue else { return [] }
        return children.compactMap { (_, val) -> VariableNode? in
            guard let t = val.tupleValue, let handle = t["name"]?.stringValue else { return nil }
            let exp = t["exp"]?.stringValue ?? handle
            let typeName = t["type"]?.stringValue ?? ""
            let value = t["value"]?.stringValue ?? "{...}"
            let numChild = t["numchild"]?.stringValue.flatMap(Int.init) ?? 0
            return VariableNode(id: handle, name: exp, expression: exp, typeName: typeName, value: value, childCount: numChild)
        }
    }

    public func updateVariables() async throws -> [VariableDelta] {
        let resp = try await runMI("-var-update --all-values *")
        guard let changelist = resp.results["changelist"]?.listValue else { return [] }
        return changelist.compactMap { entry -> VariableDelta? in
            guard let t = entry.tupleValue,
                  let name = t["name"]?.stringValue,
                  let val = t["value"]?.stringValue
            else { return nil }
            return VariableDelta(id: name, newValue: val)
        }
    }

    public func evaluateExpression(_ expr: String, frameIndex: Int) async throws -> EvalResult {
        let escaped = escapeMI(expr)
        let scope = try await buildThreadFrameOptions(threadID: nil, frameIndex: frameIndex)
        let resp = try await runMI("-data-evaluate-expression \(scope)\"\(escaped)\"")
        let val = resp.results["value"]?.stringValue ?? ""
        return EvalResult(expression: expr, value: val)
    }

    /// GDB/MI forbids `--frame` without `--thread`. Only emit `--frame` when `--thread` is present,
    /// otherwise select the frame directly when non-zero.
    private func buildThreadFrameOptions(threadID: String?, frameIndex: Int) async throws -> String {
        if let tid = threadID, !tid.isEmpty {
            return "--thread \(tid) --frame \(frameIndex) "
        }
        if frameIndex > 0 {
            // On failure the query that follows reads the wrong frame.
            await runTolerated("-stack-select-frame \(frameIndex)", level: .error)
        }
        return ""
    }

    // MARK: - Console & QEMU Monitor

    public func executeConsoleCommand(_ command: String) async throws -> String {
        let escaped = escapeMI(command)
        let resp = try await runMI("-interpreter-exec console \"\(escaped)\"", captureConsole: true)
        return resp.capturedConsole
    }

    public func executeMonitorCommand(_ command: String) async throws -> String {
        let escaped = escapeMI("monitor \(command)")
        let resp = try await runMI("-interpreter-exec console \"\(escaped)\"", captureConsole: true)
        return resp.capturedConsole
    }

    // MARK: - Internal Helpers

    private func runMI(
        _ command: String,
        captureConsole: Bool = false,
        timeoutSeconds: Double = 15.0
    ) async throws -> MI3CommandResponse {
        let resp = try await transport.send(command, captureConsole: captureConsole, timeoutSeconds: timeoutSeconds)
        if resp.isError {
            throw BackendError.commandFailed(command: command, message: resp.errorMessage)
        }
        return resp
    }

    /// Runs `command`, whose failure the caller tolerates: the error is logged at `level` on
    /// `ArcherLog.gdb` (`.default` is notice, the warning level) and nil returned.
    @discardableResult
    private func runTolerated(
        _ command: String,
        level: OSLogType = .debug,
        timeoutSeconds: Double = 15.0
    ) async -> MI3CommandResponse? {
        await tolerate(command, level: level) { try await runMI(command, timeoutSeconds: timeoutSeconds) }
    }

    /// Runs `body`, whose failure the caller tolerates: the error is logged at `level` on
    /// `ArcherLog.gdb` and nil returned. Use it in place of a silent `try?`.
    private func tolerate<T>(
        _ operation: @autoclosure () -> String,
        level: OSLogType = .debug,
        _ body: () async throws -> T
    ) async -> T? {
        do {
            return try await body()
        } catch {
            ArcherLog.gdb.tolerated(error, operation(), level: level)
            return nil
        }
    }

    private func refreshRegisterNames() async throws {
        let resp = try await runMI("-data-list-register-names")
        if let list = resp.results["register-names"]?.listValue {
            registerNames = list.map { $0.stringValue ?? "" }
        }
    }

    private func startRecordPump() {
        readerTask?.cancel()
        readerTask = Task { [weak self] in
            guard let self else { return }
            for await record in self.transport.records {
                await self.handleAsyncRecord(record)
            }
        }
    }

    private func handleAsyncRecord(_ record: MI3Record) {
        switch record {
        case .execAsync(_, let asyncClass, let results):
            if asyncClass == "running" {
                guard !hasExited else { return }
                let tid = results["thread-id"]?.stringValue
                eventContinuation.yield(.running(threadID: tid))
            } else if asyncClass == "stopped" {
                guard !isConnecting else { return }
                let stop = parseStopInfo(results)
                if stop.reason == .exited {
                    hasExited = true
                }
                eventContinuation.yield(.stopped(stop))
            }
        case .notifyAsync(_, let asyncClass, let results):
            if asyncClass == "thread-group-started" {
                hasExited = false
            } else if asyncClass == "thread-group-exited" {
                guard !isConnecting else { return }
                if !hasExited {
                    hasExited = true
                    ArcherLog.gdb.notice("Target exited with status \(results["exit-code"]?.stringValue ?? "0", privacy: .public)")
                    eventContinuation.yield(.stopped(StopInfo(reason: .exited)))
                }
            } else if asyncClass == "gdb-exited" {
                ArcherLog.gdb.notice("Session ended: gdb exited with status \(results["status"]?.stringValue ?? "?", privacy: .public)")
                isConnected = false
                if !hasExited {
                    let status = results["status"]?.stringValue ?? "?"
                    eventContinuation.yield(.disconnected(reason: "GDB exited with status \(status)"))
                }
            }
        case .consoleStream(let text):
            eventContinuation.yield(.consoleOutput(.debugger, text))
        case .targetStream(let text):
            eventContinuation.yield(.consoleOutput(.target, text))
        case .logStream(let text):
            eventContinuation.yield(.consoleOutput(.log, text))
        case .wireLog(let text):
            eventContinuation.yield(.consoleOutput(.wire, text))
        default:
            break
        }
    }

    private func parseStopInfo(_ results: [String: MI3Value]) -> StopInfo {
        let rawReason = results["reason"]?.stringValue ?? ""
        let reason: StopReason
        switch rawReason {
        case "breakpoint-hit": reason = .breakpointHit
        case "watchpoint-trigger", "read-watchpoint-trigger", "access-watchpoint-trigger": reason = .watchpointTrigger
        case "end-stepping-range": reason = .endSteppingRange
        case "function-finished": reason = .functionFinished
        case "signal-received": reason = .signalReceived
        case "exited", "exited-normally": reason = .exited
        default: reason = .paused
        }

        let frame = results["frame"]?.tupleValue
        let addr = frame?["addr"]?.stringValue.flatMap(Address.init(hexString:))
        let fn = frame?["func"]?.stringValue
        let file = frame?["file"]?.stringValue
        let full = frame?["fullname"]?.stringValue ?? file
        let line = frame?["line"]?.stringValue.flatMap(Int.init)
        let loc = (file != nil && line != nil) ? SourceLocation(file: file!, fullPath: full, line: line!) : nil

        if let archStr = frame?["arch"]?.stringValue {
            let detected = TargetArchitecture.fromGDBString(archStr)
            if detected != .unknown { currentArch = detected }
        }

        return StopInfo(
            reason: reason,
            address: addr,
            threadID: results["thread-id"]?.stringValue,
            location: loc,
            functionName: fn,
            breakpointID: results["bkptno"]?.stringValue,
            signalName: results["signal-name"]?.stringValue,
            signalMeaning: results["signal-meaning"]?.stringValue
        )
    }

    private func parseBreakpointTuple(
        _ t: [String: MI3Value],
        overrideKind: BreakpointKind? = nil,
        logMessage: String? = nil
    ) -> Breakpoint {
        let id = t["number"]?.stringValue ?? "?"
        let rawType = t["type"]?.stringValue ?? ""
        let kind: BreakpointKind = overrideKind ?? (rawType.contains("hw") ? .hardware : .software)
        let firstLocTuple = t["locations"]?.listValue?.first?.tupleValue
        let addr = (t["addr"]?.stringValue ?? firstLocTuple?["addr"]?.stringValue).flatMap(Address.init(hexString:))
        var file = t["file"]?.stringValue ?? firstLocTuple?["file"]?.stringValue
        var full = t["fullname"]?.stringValue ?? firstLocTuple?["fullname"]?.stringValue ?? file
        var line = (t["line"]?.stringValue ?? firstLocTuple?["line"]?.stringValue).flatMap(Int.init)
        if (file == nil || line == nil),
           let orig = t["original-location"]?.stringValue,
           let colon = orig.lastIndex(of: ":"),
           let parsedLine = Int(orig[orig.index(after: colon)...]) {
            let parsedFile = String(orig[..<colon])
            if !parsedFile.isEmpty && !parsedFile.hasPrefix("*") {
                file = file ?? parsedFile
                full = full ?? parsedFile
                line = line ?? parsedLine
            }
        }
        let loc = (file != nil && line != nil) ? SourceLocation(file: file!, fullPath: full, line: line!) : nil
        return Breakpoint(
            id: id,
            kind: kind,
            address: addr,
            location: loc,
            symbol: t["func"]?.stringValue,
            originalLocation: t["original-location"]?.stringValue ?? addr?.shortHex ?? "",
            enabled: (t["enabled"]?.stringValue ?? "y") == "y",
            condition: t["cond"]?.stringValue,
            hitCount: t["times"]?.stringValue.flatMap(Int.init) ?? 0,
            logMessage: logMessage
        )
    }

    private func parseInstructionTuple(
        _ t: [String: MI3Value],
        sourceFile: String? = nil,
        sourceLine: Int? = nil
    ) -> DisassemblyInstruction? {
        guard let addrStr = t["address"]?.stringValue, let addr = Address(hexString: addrStr),
              let inst = t["inst"]?.stringValue else { return nil }
        return DisassemblyInstruction(
            address: addr,
            opcodes: t["opcodes"]?.stringValue ?? "",
            fullText: inst,
            functionName: t["func-name"]?.stringValue,
            functionOffset: t["offset"]?.stringValue.flatMap(Int.init),
            sourceFile: sourceFile,
            sourceLine: sourceLine
        )
    }

    private func escapeMI(_ str: String) -> String {
        str.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    private func decodeHexBytes(_ hex: String) -> Data {
        var data = Data()
        data.reserveCapacity(hex.count / 2)
        var idx = hex.startIndex
        while idx < hex.endIndex {
            let next = hex.index(idx, offsetBy: 2, limitedBy: hex.endIndex) ?? hex.endIndex
            if let byte = UInt8(hex[idx..<next], radix: 16) {
                data.append(byte)
            }
            idx = next
        }
        return data
    }

    private func parseQEMUPhysicalDump(_ raw: String, expectedCount: Int) -> Data {
        var bytes = Data()
        for line in raw.components(separatedBy: .newlines) {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let rhs = line[line.index(after: colon)...]
            for token in rhs.split(whereSeparator: { $0.isWhitespace }) {
                let s = String(token)
                if s.hasPrefix("0x"), let b = UInt8(s.dropFirst(2), radix: 16) {
                    bytes.append(b)
                }
            }
        }
        if bytes.count < expectedCount {
            bytes.append(Data(repeating: 0, count: expectedCount - bytes.count))
        }
        return bytes.prefix(expectedCount)
    }

    /// Fallback for SSH/remote GDB sessions where source exists on the GDB host but not locally on macOS.
    public func fetchVirtualSource(path: String) async -> String? {
        guard isConnected, !path.isEmpty else { return nil }
        guard let output = await tolerate("Listing \(path) through gdb", { try await executeConsoleCommand("list \(path):1,5000") }),
              !output.isEmpty,
              !output.contains("No such file or directory"),
              !output.contains("No source file named")
        else { return nil }

        var numbered: [Int: String] = [:]
        var maxLine = 0
        for rawLine in output.components(separatedBy: .newlines) {
            guard let tab = rawLine.firstIndex(of: "\t") else { continue }
            let prefix = rawLine[..<tab].trimmingCharacters(in: .whitespaces)
            guard let num = Int(prefix), num > 0 else { continue }
            let code = String(rawLine[rawLine.index(after: tab)...])
            numbered[num] = code
            if num > maxLine { maxLine = num }
        }
        guard maxLine > 0 else { return nil }
        return (1...maxLine).map { numbered[$0] ?? "" }.joined(separator: "\n")
    }

    public static func parseInfoProcMappings(_ text: String) -> [MemoryRegion] {
        var regions: [MemoryRegion] = []
        for line in text.components(separatedBy: .newlines) {
            // Pattern: 0x555555555000  0x555555556000  0x1000  0x1000  r-xp  /path/to/bin
            let parts = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            guard parts.count >= 4,
                  parts[0].hasPrefix("0x"),
                  parts[1].hasPrefix("0x"),
                  let start = Address(hexString: parts[0]),
                  let end = Address(hexString: parts[1])
            else { continue }

            var perms: MemoryPermissions = []
            var nameStartIdx = 4
            if parts.count >= 5, parts[4].count >= 3,
               parts[4].allSatisfy({ "rwxps-".contains($0) }) {
                let p = parts[4].lowercased()
                if p.contains("r") { perms.insert(.read) }
                if p.contains("w") { perms.insert(.write) }
                if p.contains("x") { perms.insert(.execute) }
                nameStartIdx = 5
            } else {
                perms = [.read]
            }

            let name = parts.count > nameStartIdx
                ? parts[nameStartIdx...].joined(separator: " ")
                : "[anonymous]"
            regions.append(MemoryRegion(start: start, end: end, permissions: perms, name: name))
        }
        return regions
    }

    public static func parseInfoFilesRegions(_ text: String) -> [MemoryRegion] {
        var regions: [MemoryRegion] = []
        for line in text.components(separatedBy: .newlines) {
            // Pattern: \t0x0000555555555040 - 0x000055555555516a is .text [in /path]
            let parts = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            guard parts.count >= 5,
                  parts[0].hasPrefix("0x"),
                  parts[1] == "-",
                  parts[2].hasPrefix("0x"),
                  parts[3] == "is",
                  let start = Address(hexString: parts[0]),
                  let end = Address(hexString: parts[2])
            else { continue }

            let name = parts.dropFirst(4).joined(separator: " ")
            var perms: MemoryPermissions = [.read]
            if name.contains(".text") || name.contains(".init") || name.contains(".plt") || name.contains(".fini") {
                perms.insert(.execute)
            }
            if name.contains(".data") || name.contains(".bss") || name.contains(".got") || name.contains(".dynamic") {
                perms.insert(.write)
            }
            regions.append(MemoryRegion(start: start, end: end, permissions: perms, name: name))
        }
        return regions
    }

    public static func parseQEMUInfoMem(_ text: String) -> [MemoryRegion] {
        var regions: [MemoryRegion] = []
        for line in text.components(separatedBy: .newlines) {
            // Pattern: ffff800000100000-ffff800000104000 0000000000004000 -rw
            let parts = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            guard parts.count >= 3, parts[0].contains("-") else { continue }
            let bounds = parts[0].split(separator: "-")
            guard bounds.count == 2,
                  let start = Address(hexString: String(bounds[0])),
                  let end = Address(hexString: String(bounds[1])) else { continue }
            let permStr = parts[2].lowercased()
            var perms: MemoryPermissions = [.read]
            if permStr.contains("w") { perms.insert(.write) }
            if permStr.contains("x") || (!permStr.contains("nx") && !permStr.contains("w")) {
                perms.insert(.execute)
            }
            regions.append(MemoryRegion(start: start, end: end, permissions: perms, name: "MMU Mapping"))
        }
        return regions
    }

    public func fetchSourceFiles() async throws -> [String] {
        let resp = try await runMI("-file-list-exec-source-files", timeoutSeconds: 8.0)
        guard let list = resp.results["files"]?.listValue else { return [] }
        var seen = Set<String>()
        var files: [String] = []
        for entry in list {
            guard let t = entry.tupleValue else { continue }
            guard let path = t["fullname"]?.stringValue ?? t["file"]?.stringValue, !path.isEmpty else { continue }
            if seen.insert(path).inserted {
                files.append(path)
            }
        }
        return files.sorted()
    }

    /// Minimal symbols (`maint print msymbols`) for addresses and kinds, with source locations
    /// from `-symbol-info-functions` / `-variables` (GDB 10+) where debug info has them.
    public func fetchSymbols() async throws -> [SymbolInfo] {
        let escaped = escapeMI("maint print msymbols")
        let resp = try await runMI("-interpreter-exec console \"\(escaped)\"", captureConsole: true, timeoutSeconds: 60)
        let symbols = GDBSymbolTable.parseMaintMsymbols(resp.capturedConsole)
        guard !symbols.isEmpty else { return [] }
        // GDB 10+ only; older gdbs give symbols without source locations.
        let functions = await runTolerated("-symbol-info-functions", timeoutSeconds: 30)
            .map { GDBSymbolTable.parseDebugLocations($0.results) } ?? [:]
        let variables = await runTolerated("-symbol-info-variables", timeoutSeconds: 30)
            .map { GDBSymbolTable.parseDebugLocations($0.results) } ?? [:]
        return GDBSymbolTable.mergeDebugLocations(functions: functions, variables: variables, into: symbols)
    }
}
