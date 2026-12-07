import Foundation

/// Prints formatted log lines to stdout (`--log-traffic`) in the order they are submitted.
///
/// Formatting and printing run on one serial queue, off the caller's actor, so a burst of
/// wire traffic doesn't hold up the transport and lines from gdb and lldb-dap never
/// interleave or reorder.
public enum TerminalLogPrinter {
    private static let queue = DispatchQueue(label: "dev.sahayaraj.archer.terminal-log", qos: .utility)

    /// Formats `spans` on the print queue and prints them as one ANSI-colored line.
    public static func print(_ spans: @escaping @Sendable () -> [StyledLogSpan]) {
        queue.async {
            Swift.print(LogPrettyFormatter.renderANSI(spans()))
            fflush(stdout)
        }
    }
}
