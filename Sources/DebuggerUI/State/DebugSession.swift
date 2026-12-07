import Foundation
import DebuggerCore

/// The slice of the debugging session that feature stores may read and drive.
///
/// `DebugStore` is the only production conformer. Feature stores hold it weakly and never
/// reach each other directly: anything spanning several features goes through the session.
@MainActor
protocol DebugSession: AnyObject {
    var backend: (any DebuggerBackend)? { get }
    var status: SessionStatus { get }
    var architecture: TargetArchitecture { get }
    var capabilities: BackendCapabilities { get }
    var activePC: Address? { get }
    var selectedFrameIndex: Int { get }
    var currentThreadID: String? { get }

    /// Latest register snapshot (branch analysis, stack pointer lookup).
    var registerValues: [RegisterValue] { get }
    /// Source location of the innermost stack frame.
    var topFrameLocation: SourceLocation? { get }
    /// Source paths referenced by stack frames and breakpoints, in that order.
    var referencedSourcePaths: [String] { get }

    /// Marks the start of a user-visible load; pair with `endLoading`.
    func beginLoading(_ label: String) -> UUID
    func endLoading(_ token: UUID)
    /// Records a failure in the unified log (`ArcherLog.session`); never in the console tabs.
    func report(_ message: String)
    /// Runs a backend operation with a loading indicator, logging any error to the console.
    func runBackendAction(_ operation: @escaping @MainActor (any DebuggerBackend) async throws -> Void)
    /// Re-syncs every visible view with the target.
    func refreshAll(forceFull: Bool) async
    /// Loads disassembly for a source file when the workspace shows disassembly.
    func syncWorkspaceToSourceFile(path: String, line: Int?) async
}
