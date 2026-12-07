import Foundation

/// The container format of a file picked as a debug target.
public enum BinaryFormat: String, Hashable, Sendable, CaseIterable {
    case machO
    /// A fat Mach-O holding one slice per architecture.
    case machOUniversal
    case elf
    case unknown

    public var displayName: String {
        switch self {
        case .machO: "Mach-O"
        case .machOUniversal: "Universal Mach-O"
        case .elf: "ELF"
        case .unknown: "Unknown format"
        }
    }

    /// Whether `other` is the same family (a universal Mach-O counts as Mach-O).
    public func isSameFamily(as other: BinaryFormat) -> Bool {
        family == other.family
    }

    private var family: String {
        switch self {
        case .machO, .machOUniversal: "macho"
        case .elf: "elf"
        case .unknown: "unknown"
        }
    }
}

/// What kind of image a binary is, from its Mach-O `filetype` or ELF `e_type`.
public enum BinaryKind: String, Hashable, Sendable {
    case executable
    case library
    /// A relocatable object (`.o`).
    case object
    /// The DWARF file inside a `.dSYM`, or a separate ELF debug file.
    case debugSymbols
    case core
    case other

    public var displayName: String {
        switch self {
        case .executable: "executable"
        case .library: "shared library"
        case .object: "object file"
        case .debugSymbols: "debug-symbol file"
        case .core: "core dump"
        case .other: "image"
        }
    }
}

/// A `.dSYM` found for (or given with) a Mach-O binary.
public struct DSYMMatch: Hashable, Sendable {
    public let path: String
    /// Whether the dSYM's UUIDs include the binary's; nil when either UUID could not be read.
    public let uuidMatches: Bool?

    public init(path: String, uuidMatches: Bool?) {
        self.path = path
        self.uuidMatches = uuidMatches
    }
}

/// The object files a Mach-O debug map (`N_OSO` stabs) points to.
public struct DebugMapStatus: Hashable, Sendable {
    public let objectFiles: Int
    public let missing: Int
    /// The first missing object file, for the message.
    public let firstMissing: String?

    public init(objectFiles: Int, missing: Int, firstMissing: String?) {
        self.objectFiles = objectFiles
        self.missing = missing
        self.firstMissing = firstMissing
    }

    public var isUsable: Bool { objectFiles > missing }
}

/// An ELF `.gnu_debuglink`: the separate file holding the debug info.
public struct DebugLinkStatus: Hashable, Sendable {
    public let name: String
    /// Where the file was found, if anywhere.
    public let foundPath: String?

    public init(name: String, foundPath: String?) {
        self.name = name
        self.foundPath = foundPath
    }
}

/// Where the source-level debug info a debugger will use comes from.
public enum DebugInfoSource: Hashable, Sendable {
    case embeddedDWARF
    case dsym(path: String)
    case debugMap(objectFiles: Int, missing: Int)
    case debugLink(path: String)
    case none

    public var isAvailable: Bool { self != .none }

    public var displayName: String {
        switch self {
        case .embeddedDWARF: "embedded DWARF"
        case .dsym: "dSYM"
        case .debugMap: "debug map (object files)"
        case .debugLink: "separate debug file"
        case .none: "no debug info"
        }
    }
}

/// What `BinaryInspector` learned about a file, for the slice a debugger will use.
public struct BinaryInfo: Hashable, Sendable {
    public let path: String
    public let format: BinaryFormat
    public let kind: BinaryKind
    /// The architecture of the inspected slice.
    public let architecture: TargetArchitecture
    /// Every slice of a universal binary, in file order; one entry otherwise.
    public let slices: [TargetArchitecture]
    /// Mach-O `LC_UUID` or ELF GNU build-id, as uppercase hex (Mach-O UUIDs dashed).
    public let uuid: String?
    public let isPIE: Bool
    /// Whether it still has function symbols (it is not fully stripped).
    public let hasSymbolTable: Bool
    public let hasEmbeddedDWARF: Bool
    public let dsym: DSYMMatch?
    public let debugMap: DebugMapStatus?
    public let debugLink: DebugLinkStatus?
    /// The language its symbol names point to; nil when there are none to go by.
    public let language: ProgramLanguage?

    public init(
        path: String,
        format: BinaryFormat,
        kind: BinaryKind = .other,
        architecture: TargetArchitecture = .unknown,
        slices: [TargetArchitecture] = [],
        uuid: String? = nil,
        isPIE: Bool = false,
        hasSymbolTable: Bool = false,
        hasEmbeddedDWARF: Bool = false,
        dsym: DSYMMatch? = nil,
        debugMap: DebugMapStatus? = nil,
        debugLink: DebugLinkStatus? = nil,
        language: ProgramLanguage? = nil
    ) {
        self.path = path
        self.format = format
        self.kind = kind
        self.architecture = architecture
        self.slices = slices
        self.uuid = uuid
        self.isPIE = isPIE
        self.hasSymbolTable = hasSymbolTable
        self.hasEmbeddedDWARF = hasEmbeddedDWARF
        self.dsym = dsym
        self.debugMap = debugMap
        self.debugLink = debugLink
        self.language = language
    }

    /// The debug info a debugger will pick, best first: embedded DWARF, a matching dSYM, the
    /// debug map, a found `.gnu_debuglink` file.
    public var debugInfo: DebugInfoSource {
        if hasEmbeddedDWARF { return .embeddedDWARF }
        if let dsym, dsym.uuidMatches != false { return .dsym(path: dsym.path) }
        if let debugMap, debugMap.isUsable {
            return .debugMap(objectFiles: debugMap.objectFiles, missing: debugMap.missing)
        }
        if let found = debugLink?.foundPath { return .debugLink(path: found) }
        return .none
    }

    /// "Mach-O arm64 executable", "ELF AArch64 shared library".
    public var summary: String {
        let format = self.format == .machOUniversal ? "Universal Mach-O" : self.format.displayName
        guard self.format != .unknown else { return format }
        let arch = architecture == .unknown ? "" : " \(architecture.shortName)"
        return "\(format)\(arch) \(kind.displayName)"
    }
}

public extension TargetArchitecture {
    /// The architecture this Mac runs natively.
    static var host: TargetArchitecture {
        #if arch(arm64)
        return .aarch64
        #else
        return .x86_64
        #endif
    }

    /// Compact name for one-line summaries ("arm64", "x86_64").
    var shortName: String {
        switch self {
        case .aarch64: "arm64"
        case .x86_64: "x86_64"
        case .x86_32: "i386"
        case .x86_16: "i8086"
        case .riscv64: "riscv64"
        case .arm32: "arm"
        case .unknown: "unknown"
        }
    }
}
