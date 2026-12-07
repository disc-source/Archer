import Foundation
import DebuggerCore

/// A target connected to before: the file, the backend and the whole config used.
public struct RecentTarget: Codable, Equatable, Sendable, Identifiable {
    public let path: String
    public let backendID: String
    /// Mach-O UUID or ELF build-id when connected, to tell a rebuilt file apart.
    public let uuid: String?
    public let lastUsed: Date
    public let config: TargetConnectionConfig

    public var id: String { "\(backendID)|\(path)" }

    public init(path: String, backendID: String, uuid: String?, lastUsed: Date, config: TargetConnectionConfig) {
        self.path = path
        self.backendID = backendID
        self.uuid = uuid
        self.lastUsed = lastUsed
        self.config = config
    }
}

/// The most-recently-used list, newest first.
public enum RecentTargets {
    public static let limit = 8

    /// `list` with `entry` moved (or added) to the front, capped at `limit`.
    public static func recording(_ entry: RecentTarget, in list: [RecentTarget]) -> [RecentTarget] {
        Array(([entry] + list.filter { $0.id != entry.id }).prefix(limit))
    }

    /// The entry to record for connecting with `config`; nil when the backend takes no file or
    /// none is set.
    public static func entry(for config: TargetConnectionConfig, descriptors: [BackendDescriptor],
                             uuid: String?, now: Date = Date()) -> RecentTarget? {
        guard let files = descriptors.first(where: { $0.id == config.backendID })?.targetFiles else { return nil }
        let path = files.request(for: config).path
        guard !path.isEmpty else { return nil }
        return RecentTarget(path: path, backendID: config.backendID, uuid: uuid, lastUsed: now, config: config)
    }
}

/// How a recent target's file looks now.
public enum RecentTargetState: Equatable, Sendable {
    case unchanged
    /// The file is gone.
    case missing
    /// The file was rebuilt since (its UUID / build-id changed).
    case rebuilt
}

/// One row of the Recent list.
public struct RecentTargetModel: Identifiable, Equatable, Sendable {
    public let id: String
    public let fileName: String
    /// The file's folder, with the home folder as "~" ("~/src/hello").
    public let directory: String
    /// The backend's display name ("LLDB").
    public let backendName: String
    /// The backend's SF Symbol.
    public let backendIcon: String
    public let state: RecentTargetState
    public let isCurrent: Bool

    /// "~/src/hello · LLDB"
    public var detail: String { "\(directory) · \(backendName)" }

    public static func make(_ list: [RecentTarget], states: [String: RecentTargetState],
                            descriptors: [BackendDescriptor], draft: TargetConnectionConfig,
                            home: String = NSHomeDirectory()) -> [RecentTargetModel] {
        let draftPath = descriptors.first { $0.id == draft.backendID }?.targetFiles?.request(for: draft).path
        return list.map { entry in
            let dir = (entry.path as NSString).deletingLastPathComponent
            let shortDir = dir.hasPrefix(home) ? "~" + dir.dropFirst(home.count) : dir
            let backend = descriptors.first { $0.id == entry.backendID }
            return RecentTargetModel(
                id: entry.id,
                fileName: (entry.path as NSString).lastPathComponent,
                directory: shortDir,
                backendName: backend?.displayName ?? entry.backendID,
                backendIcon: backend?.iconName ?? "questionmark.square.dashed",
                state: states[entry.id] ?? .unchanged,
                isCurrent: entry.backendID == draft.backendID && entry.path == draftPath
            )
        }
    }
}
