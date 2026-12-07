import Foundation
import os

/// Archer's unified-logging channels (`os.Logger`): one subsystem, one category per component.
///
/// Levels, from least to most severe:
/// - `debug`: tolerated failures and per-message detail, including every wire line (`wire`).
/// - `info`: debugger stderr output.
/// - `notice`: session lifecycle, plus degraded behavior the session carries on through (the
///   warning level: `os.Logger` has no `warn`).
/// - `error`: failures that leave the session or the target in a state the user didn't ask for.
///
/// `debug` and `info` are off by default and cost almost nothing while off. To choose levels
/// without rebuilding (`sudo` is needed, and the full path dodges zsh's `log` builtin; `--category <name>` narrows the change to one channel):
///
///     sudo /usr/bin/log config --subsystem dev.sahayaraj.archer --mode level:debug   # everything
///     sudo /usr/bin/log config --subsystem dev.sahayaraj.archer --mode level:off     # disable
///     sudo /usr/bin/log config --subsystem dev.sahayaraj.archer --reset              # back to defaults
///
/// To watch: Console.app, or
///
///     /usr/bin/log stream --level debug --predicate 'subsystem == "dev.sahayaraj.archer"'
///
/// Messages mark commands and error text `.public`: they are debugger protocol text, and logs
/// that show `<private>` in their place are no use for diagnosing a session.
public enum ArcherLog {
    /// The app's bundle identifier, so a packaged app and `swift run` log to the same place.
    public static let subsystem = "dev.sahayaraj.archer"

    /// The GDB/MI3 backend and its gdb process.
    public static let gdb = Logger(subsystem: subsystem, category: "gdb")
    /// The LLDB backend and its lldb-dap process.
    public static let lldb = Logger(subsystem: subsystem, category: "lldb")
    /// Every line sent to or received from gdb / lldb-dap, at `debug`.
    public static let wire = Logger(subsystem: subsystem, category: "wire")
    /// Archer's own session messages: connection and fetch failures, failed actions, symbols
    /// loaded, detach / terminate. Never shown in the debugger's tabs, which carry only the
    /// debugger's and the program's output.
    public static let session = Logger(subsystem: subsystem, category: "session")
}

extension Logger {
    /// Logs an `error` thrown by `operation`, which the caller tolerates and carries on from.
    public func tolerated(_ error: Error, _ operation: String, level: OSLogType = .debug) {
        log(level: level, "\(operation, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
    }
}
