import Foundation
import DebuggerCore

/// Display-ready data for one thread / QEMU vCPU row.
public struct ThreadRowModel: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    /// "function · pc", present only when both are known.
    public let detail: String?
    public let isCurrent: Bool

    public init(id: String, name: String, detail: String? = nil, isCurrent: Bool = false) {
        self.id = id
        self.name = name
        self.detail = detail
        self.isCurrent = isCurrent
    }

    public init(thread: ThreadInfo) {
        var detail: String?
        if let fn = thread.functionName, let pc = thread.pc {
            detail = "\(fn) · \(pc.shortHex)"
        }
        self.init(id: thread.id, name: thread.name, detail: detail, isCurrent: thread.isCurrent)
    }
}

/// Display-ready data for one call-stack frame row.
public struct FrameRowModel: Identifiable, Hashable, Sendable {
    public var id: Int { level }
    public let level: Int
    public let functionName: String
    public let addressText: String
    /// Source location display name, when the frame has debug info.
    public let locationText: String?
    public let isSelected: Bool

    public var levelLabel: String { "#\(level)" }

    public init(level: Int, functionName: String, addressText: String, locationText: String? = nil, isSelected: Bool = false) {
        self.level = level
        self.functionName = functionName
        self.addressText = addressText
        self.locationText = locationText
        self.isSelected = isSelected
    }

    public init(frame: StackFrame, selectedLevel: Int) {
        self.init(
            level: frame.level,
            functionName: frame.functionName,
            addressText: frame.address.shortHex,
            locationText: frame.location?.displayName,
            isSelected: frame.level == selectedLevel
        )
    }
}

/// Complete input for the call stack & vCPU cores panel view.
public struct CallStackAndCoresPanelModel: Hashable, Sendable {
    public let threads: [ThreadRowModel]
    public let frames: [FrameRowModel]

    /// Header badge, e.g. "4 core(s)"; nil when there are no threads.
    public var coreCountLabel: String? {
        threads.isEmpty ? nil : "\(threads.count) core(s)"
    }

    public static let empty = CallStackAndCoresPanelModel(threads: [], frames: [])

    public init(threads: [ThreadRowModel], frames: [FrameRowModel]) {
        self.threads = threads
        self.frames = frames
    }

    public static func make(
        threads: [ThreadInfo],
        frames: [StackFrame],
        selectedFrameLevel: Int
    ) -> CallStackAndCoresPanelModel {
        CallStackAndCoresPanelModel(
            threads: threads.map(ThreadRowModel.init(thread:)),
            frames: frames.map { FrameRowModel(frame: $0, selectedLevel: selectedFrameLevel) }
        )
    }
}

/// User intents emitted by the call stack & vCPU cores panel.
public enum CallStackAndCoresPanelAction: Hashable, Sendable {
    case selectThread(id: String)
    case selectFrame(level: Int)
}
