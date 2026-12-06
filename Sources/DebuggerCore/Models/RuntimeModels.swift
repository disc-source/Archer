import Foundation

public struct SourceLocation: Hashable, Codable, Sendable {
    public let file: String
    public let fullPath: String
    public let line: Int

    public init(file: String, fullPath: String? = nil, line: Int) {
        self.file = file
        self.fullPath = fullPath ?? file
        self.line = line
    }

    public var displayName: String {
        let base = (file as NSString).lastPathComponent
        return "\(base):\(line)"
    }

    /// Matches this breakpoint/frame location against a local resolved source file path,
    /// handling GDB's relative `file` paths and differing remote/build-root prefixes.
    public func matches(filePath targetPath: String) -> Bool {
        guard !targetPath.isEmpty else { return false }
        let stdTarget = (targetPath as NSString).standardizingPath
        let stdFull = (fullPath as NSString).standardizingPath
        let stdFile = (file as NSString).standardizingPath

        if stdFull == stdTarget || stdFile == stdTarget {
            return true
        }
        if !stdFile.isEmpty, !stdFile.hasPrefix("/") {
            if stdTarget == stdFile || stdTarget.hasSuffix("/" + stdFile) {
                return true
            }
        }
        if !stdTarget.hasPrefix("/") {
            if stdFull == stdTarget || stdFull.hasSuffix("/" + stdTarget) {
                return true
            }
        }

        // Cross-root absolute paths (e.g. /build/src/main.c vs /Users/me/proj/src/main.c)
        let targetComps = stdTarget.split(separator: "/")
        let fullComps = stdFull.split(separator: "/")
        if let tLast = targetComps.last, let fLast = fullComps.last, tLast == fLast {
            if targetComps.count == 1 || fullComps.count == 1 {
                return true
            }
            if targetComps.count >= 2 && fullComps.count >= 2 &&
                targetComps[targetComps.count - 2] == fullComps[fullComps.count - 2] {
                return true
            }
        }
        return false
    }
}

public enum BreakpointKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case software = "Software"
    case hardware = "Hardware (hbreak)"
    case watchWrite = "Watch Write"
    case watchRead = "Watch Read"
    case watchAccess = "Watch R/W"
    case logpoint = "Logpoint"

    public var id: String { rawValue }
}

public struct BreakpointSpec: Sendable, Equatable {
    public let kind: BreakpointKind
    public let location: String              // e.g. "main.c:42", "*0xffff800000100000", "kmain", or watch expr
    public let condition: String?
    public let temporary: Bool
    public let logMessage: String?

    public init(
        kind: BreakpointKind = .software,
        location: String,
        condition: String? = nil,
        temporary: Bool = false,
        logMessage: String? = nil
    ) {
        self.kind = kind
        self.location = location
        self.condition = condition
        self.temporary = temporary
        self.logMessage = logMessage
    }
}

public struct Breakpoint: Identifiable, Hashable, Sendable {
    public let id: String
    public let kind: BreakpointKind
    public let address: Address?
    public let location: SourceLocation?
    public let symbol: String?
    public let originalLocation: String
    public var enabled: Bool
    public var condition: String?
    public var hitCount: Int
    public var logMessage: String?

    public init(
        id: String,
        kind: BreakpointKind,
        address: Address? = nil,
        location: SourceLocation? = nil,
        symbol: String? = nil,
        originalLocation: String,
        enabled: Bool = true,
        condition: String? = nil,
        hitCount: Int = 0,
        logMessage: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.address = address
        self.location = location
        self.symbol = symbol
        self.originalLocation = originalLocation
        self.enabled = enabled
        self.condition = condition
        self.hitCount = hitCount
        self.logMessage = logMessage
    }
}

public struct ThreadInfo: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let targetID: String
    public let state: String
    public let core: String?
    public let pc: Address?
    public let functionName: String?
    public let isCurrent: Bool

    public init(
        id: String,
        name: String,
        targetID: String,
        state: String,
        core: String? = nil,
        pc: Address? = nil,
        functionName: String? = nil,
        isCurrent: Bool = false
    ) {
        self.id = id
        self.name = name
        self.targetID = targetID
        self.state = state
        self.core = core
        self.pc = pc
        self.functionName = functionName
        self.isCurrent = isCurrent
    }
}

public struct StackFrame: Identifiable, Hashable, Sendable {
    public var id: Int { level }
    public let level: Int
    public let address: Address
    public let functionName: String
    public let location: SourceLocation?
    public let architecture: TargetArchitecture?

    public init(
        level: Int,
        address: Address,
        functionName: String,
        location: SourceLocation? = nil,
        architecture: TargetArchitecture? = nil
    ) {
        self.level = level
        self.address = address
        self.functionName = functionName
        self.location = location
        self.architecture = architecture
    }
}

public struct MemoryChunk: Hashable, Sendable {
    public let address: Address
    public let space: MemorySpace
    public let bytes: Data
    public let unreadableOffsets: Set<Int>

    public init(address: Address, space: MemorySpace = .virtual, bytes: Data, unreadableOffsets: Set<Int> = []) {
        self.address = address
        self.space = space
        self.bytes = Data(bytes)
        self.unreadableOffsets = unreadableOffsets
    }
}

public struct MemoryPermissions: OptionSet, Hashable, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    public static let read    = Self(rawValue: 1 << 0)
    public static let write   = Self(rawValue: 1 << 1)
    public static let execute = Self(rawValue: 1 << 2)

    public var badge: String {
        "\(contains(.read) ? "R" : "-")\(contains(.write) ? "W" : "-")\(contains(.execute) ? "X" : "-")"
    }
}

public struct MemoryRegion: Identifiable, Hashable, Sendable {
    public let id: String
    public let start: Address
    public let end: Address
    public let permissions: MemoryPermissions
    public let name: String
    public let physicalBase: Address?

    public init(
        start: Address,
        end: Address,
        permissions: MemoryPermissions,
        name: String,
        physicalBase: Address? = nil
    ) {
        self.id = "\(start.rawValue)-\(end.rawValue)-\(name)"
        self.start = start
        self.end = end
        self.permissions = permissions
        self.name = name
        self.physicalBase = physicalBase
    }

    public var sizeBytes: UInt64 {
        end.rawValue >= start.rawValue ? end.rawValue - start.rawValue : 0
    }
}

/// What a symbol-table entry names.
public enum SymbolKind: String, Hashable, Sendable {
    case function
    case variable
}

/// One entry of the target's symbol table (ELF / Mach-O symbols, enriched with debug info).
public struct SymbolInfo: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let kind: SymbolKind
    public let address: Address
    /// Bytes covered, when known (may be estimated from the next symbol's address).
    public let size: UInt64?
    public let isGlobal: Bool
    /// Section such as `.text`, when known.
    public let section: String?
    /// Object file basename, when known.
    public let module: String?
    /// Source file and line from debug info.
    public let file: String?
    public let line: Int?

    public init(
        name: String,
        kind: SymbolKind,
        address: Address,
        size: UInt64? = nil,
        isGlobal: Bool = true,
        section: String? = nil,
        module: String? = nil,
        file: String? = nil,
        line: Int? = nil
    ) {
        self.id = "\(module ?? "")|\(address.rawValue)|\(name)"
        self.name = name
        self.kind = kind
        self.address = address
        self.size = size
        self.isGlobal = isGlobal
        self.section = section
        self.module = module
        self.file = file
        self.line = line
    }

    /// Exclusive end, when the size is known and non-zero.
    public var end: Address? {
        guard let size, size > 0 else { return nil }
        let (sum, overflow) = address.rawValue.addingReportingOverflow(size)
        return overflow ? nil : Address(sum)
    }

    /// A copy with the given size.
    public func withSize(_ size: UInt64?) -> SymbolInfo {
        SymbolInfo(name: name, kind: kind, address: address, size: size, isGlobal: isGlobal,
                   section: section, module: module, file: file, line: line)
    }

    /// A copy with the given debug location.
    public func withLocation(file: String?, line: Int?) -> SymbolInfo {
        SymbolInfo(name: name, kind: kind, address: address, size: size, isGlobal: isGlobal,
                   section: section, module: module, file: file, line: line)
    }
}

public struct VariableNode: Identifiable, Hashable, Sendable {
    public let id: String            // backend variable handle or scoped path
    public let name: String
    public let expression: String
    public let typeName: String
    public var value: String
    public let childCount: Int
    public var children: [VariableNode]?

    public init(
        id: String,
        name: String,
        expression: String? = nil,
        typeName: String,
        value: String,
        childCount: Int = 0,
        children: [VariableNode]? = nil
    ) {
        self.id = id
        self.name = name
        self.expression = expression ?? name
        self.typeName = typeName
        self.value = value
        self.childCount = childCount
        self.children = children
    }

    public var isExpandable: Bool { childCount > 0 || !(children?.isEmpty ?? true) }
}

public struct VariableDelta: Hashable, Sendable {
    public let id: String
    public let newValue: String

    public init(id: String, newValue: String) {
        self.id = id
        self.newValue = newValue
    }
}

public struct EvalResult: Hashable, Sendable {
    public let expression: String
    public let value: String
    public let typeName: String?
    public let address: String?
    public let dereferencedValue: String?

    public init(
        expression: String,
        value: String,
        typeName: String? = nil,
        address: String? = nil,
        dereferencedValue: String? = nil
    ) {
        self.expression = expression
        self.value = value
        self.typeName = typeName
        self.address = address
        self.dereferencedValue = dereferencedValue
    }
}

public enum StopReason: String, Sendable, Equatable {
    case breakpointHit = "Breakpoint"
    case watchpointTrigger = "Watchpoint"
    case endSteppingRange = "Step Complete"
    case functionFinished = "Function Finished"
    case signalReceived = "Signal / Exception"
    case paused = "Paused"
    case exited = "Exited"
    case unknown = "Stopped"
}

public struct StopInfo: Hashable, Sendable {
    public let reason: StopReason
    public let address: Address?
    public let threadID: String?
    public let location: SourceLocation?
    public let functionName: String?
    public let breakpointID: String?
    public let signalName: String?
    public let signalMeaning: String?

    public init(
        reason: StopReason,
        address: Address? = nil,
        threadID: String? = nil,
        location: SourceLocation? = nil,
        functionName: String? = nil,
        breakpointID: String? = nil,
        signalName: String? = nil,
        signalMeaning: String? = nil
    ) {
        self.reason = reason
        self.address = address
        self.threadID = threadID
        self.location = location
        self.functionName = functionName
        self.breakpointID = breakpointID
        self.signalName = signalName
        self.signalMeaning = signalMeaning
    }
}
