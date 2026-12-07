import Foundation

/// The file a backend debugs and where its connection settings keep it, so the connection form
/// can inspect it and say what a session will offer.
public struct TargetFileSupport: Sendable {
    /// The formats it debugs (a universal Mach-O counts as Mach-O).
    public let formats: Set<BinaryFormat>
    /// The path setting holding the program or symbol file.
    public let programFieldKey: String
    /// The path setting holding separate debug symbols (a dSYM), if any.
    public let debugSymbolsFieldKey: String?
    /// The setting that picks the slice of a universal binary, if the backend can choose.
    public let architectureSliceKey: String?
    /// What to say while the program setting is empty; nil says nothing.
    public let emptyProgramNote: TargetNote?
    /// Where a session with these settings first pauses, for a program in the given language;
    /// nil when the backend has nothing to say.
    public let firstStop: (@Sendable (TargetConnectionConfig, ProgramLanguage?) -> FirstStop)?

    public init(
        formats: Set<BinaryFormat>,
        programFieldKey: String,
        debugSymbolsFieldKey: String? = nil,
        architectureSliceKey: String? = nil,
        emptyProgramNote: TargetNote? = nil,
        firstStop: (@Sendable (TargetConnectionConfig, ProgramLanguage?) -> FirstStop)? = nil
    ) {
        self.formats = formats
        self.programFieldKey = programFieldKey
        self.debugSymbolsFieldKey = debugSymbolsFieldKey
        self.architectureSliceKey = architectureSliceKey
        self.emptyProgramNote = emptyProgramNote
        self.firstStop = firstStop
    }

    public func accepts(_ format: BinaryFormat) -> Bool {
        formats.contains { $0.isSameFamily(as: format) }
    }

    /// What to inspect for `config`: the program path, a dSYM, and the preferred slice.
    public func request(for config: TargetConnectionConfig) -> TargetInspectionRequest {
        let slice = architectureSliceKey.flatMap { config[$0]?.string }.flatMap(TargetArchitecture.init(rawValue:))
        return TargetInspectionRequest(
            path: Self.trimmed(config[programFieldKey]?.string),
            dsymPath: Self.trimmed(debugSymbolsFieldKey.flatMap { config[$0]?.string }),
            preferredSlice: slice
        )
    }

    private static func trimmed(_ value: String?) -> String {
        value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
}

/// The inputs of one inspection; equal requests give equal results while the files don't change.
public struct TargetInspectionRequest: Hashable, Sendable {
    public let path: String
    public let dsymPath: String
    public let preferredSlice: TargetArchitecture?

    public init(path: String, dsymPath: String = "", preferredSlice: TargetArchitecture? = nil) {
        self.path = path
        self.dsymPath = dsymPath
        self.preferredSlice = preferredSlice
    }

    public func inspect(fileManager fm: FileManager = .default) -> BinaryInfo? {
        guard !path.isEmpty else { return nil }
        return BinaryInspector.inspect(path: path, dsymPath: dsymPath.isEmpty ? nil : dsymPath,
                                       preferring: preferredSlice, fileManager: fm)
    }
}

/// Where a launched program first pauses.
public enum FirstStop: Hashable, Sendable {
    /// It runs until a breakpoint or the end.
    case none
    /// At the loader's entry point, before any of the program's code.
    case entryPoint
    /// At the first of `functions` that exists (names, or `/regex/`), else the entry point.
    /// `fromSetting` when the user listed them, rather than the defaults for the language.
    case functions([String], fromSetting: Bool)
}

/// A remark about the target: what is missing and, when there is one, how to fix it.
public struct TargetNote: Hashable, Sendable {
    public enum Severity: Hashable, Sendable {
        case info
        case warning
    }

    public let severity: Severity
    public let message: String
    public let fix: String?

    public init(_ severity: Severity, _ message: String, fix: String? = nil) {
        self.severity = severity
        self.message = message
        self.fix = fix
    }
}

/// One thing a session will or won't offer for the target.
public struct TargetFeature: Hashable, Sendable, Identifiable {
    public enum Kind: String, Hashable, Sendable {
        case source
        case functionNames
        case variables
        case machineLevel
    }

    public let kind: Kind
    public let isAvailable: Bool
    public var id: String { kind.rawValue }

    public init(_ kind: Kind, _ isAvailable: Bool) {
        self.kind = kind
        self.isAvailable = isAvailable
    }

    public var title: String {
        switch kind {
        case .source: "Source view & line stepping"
        case .functionNames: "Function names"
        case .variables: "Local variables"
        case .machineLevel: "Disassembly, registers & memory"
        }
    }
}

/// What a session will offer for the picked file, worked out before connecting.
public struct TargetAssessment: Hashable, Sendable {
    /// "Mach-O arm64 executable · debug info from dSYM".
    public let summary: String
    public let features: [TargetFeature]
    public let notes: [TargetNote]
    /// Whether source-level debugging will work; nil when that can't be told (no readable file).
    public let hasSource: Bool?
    /// A registered backend that takes this file, when the selected one doesn't.
    public let suggestedBackendID: String?
    /// The slices of a universal binary (more than one), and the one inspected.
    public let slices: [TargetArchitecture]
    public let selectedSlice: TargetArchitecture?
    /// The architecture read from the file, when known.
    public let architecture: TargetArchitecture?

    public init(summary: String, features: [TargetFeature], notes: [TargetNote], hasSource: Bool?,
                suggestedBackendID: String? = nil, slices: [TargetArchitecture] = [],
                selectedSlice: TargetArchitecture? = nil, architecture: TargetArchitecture? = nil) {
        self.summary = summary
        self.features = features
        self.notes = notes
        self.hasSource = hasSource
        self.suggestedBackendID = suggestedBackendID
        self.slices = slices
        self.selectedSlice = selectedSlice
        self.architecture = architecture
    }

    /// The assessment of `info` (inspected from `request`) for `backend`; nil when the backend
    /// takes no file, or when its program setting is empty and it has nothing to say about that.
    public static func make(
        info: BinaryInfo?,
        request: TargetInspectionRequest,
        backend: BackendDescriptor,
        all descriptors: [BackendDescriptor],
        host: TargetArchitecture = .host
    ) -> TargetAssessment? {
        guard let support = backend.targetFiles else { return nil }
        guard !request.path.isEmpty else {
            guard let note = support.emptyProgramNote else { return nil }
            return TargetAssessment(summary: "No file selected", features: features(source: false, names: false),
                                    notes: [note], hasSource: false)
        }
        guard let info else {
            return TargetAssessment(summary: "File not found", features: [],
                                    notes: [TargetNote(.warning, "Nothing readable at this path.",
                                                       fix: "Check the path, or pick the file with Browse….")],
                                    hasSource: nil)
        }
        guard info.format != .unknown else {
            return TargetAssessment(summary: "Not a Mach-O or ELF file", features: [],
                                    notes: [TargetNote(.warning, "This file isn't a program or symbol file the debuggers can read.")],
                                    hasSource: nil)
        }

        var notes: [TargetNote] = []
        var suggested: String?
        if !support.accepts(info.format) {
            suggested = descriptors.first { $0.id != backend.id && $0.targetFiles?.accepts(info.format) == true }?.id
            let other = suggested.flatMap { id in descriptors.first { $0.id == id }?.displayName }
            notes.append(TargetNote(.warning, "\(backend.displayName) doesn't debug \(info.format.displayName) files.",
                                    fix: other.map { "Use \($0) for this file." }))
        }
        notes += kindNotes(info)
        notes += debugInfoNotes(info)
        if info.slices.count > 1 {
            let names = info.slices.map(\.shortName).joined(separator: ", ")
            notes.append(TargetNote(.info, "Universal binary (\(names)): debugging the \(info.architecture.shortName) slice."))
        }
        if info.format.isSameFamily(as: .machO), host == .aarch64, info.architecture == .x86_64, support.accepts(info.format) {
            notes.append(TargetNote(.info, "An x86_64 program runs under Rosetta on this Mac."))
        }

        let source = info.debugInfo.isAvailable
        let summary = ([info.summary] + [info.language?.displayName].compactMap { $0 } + [debugInfoSummary(info)])
            .joined(separator: " · ")
        // This backend can't open the file at all, so promising features would mislead.
        let fits = suggested == nil && support.accepts(info.format)
        return TargetAssessment(
            summary: summary,
            features: fits ? features(source: source, names: source || info.hasSymbolTable) : [],
            notes: notes,
            hasSource: fits ? source : nil,
            suggestedBackendID: suggested,
            slices: info.slices.count > 1 ? info.slices : [],
            selectedSlice: info.slices.count > 1 ? info.architecture : nil,
            architecture: info.architecture == .unknown ? nil : info.architecture
        )
    }

    static func features(source: Bool, names: Bool) -> [TargetFeature] {
        [TargetFeature(.source, source), TargetFeature(.variables, source),
         TargetFeature(.functionNames, names), TargetFeature(.machineLevel, true)]
    }

    static func debugInfoSummary(_ info: BinaryInfo) -> String {
        switch info.debugInfo {
        case .embeddedDWARF: "debug info embedded"
        case .dsym: "debug info from dSYM"
        case .debugMap(let total, let missing):
            missing == 0 ? "debug info from \(plural(total, "object file"))"
                : "debug info from \(total - missing) of \(plural(total, "object file"))"
        case .debugLink: "debug info in separate file"
        case .none: info.hasSymbolTable ? "no debug info" : "stripped"
        }
    }

    static func kindNotes(_ info: BinaryInfo) -> [TargetNote] {
        switch info.kind {
        case .object:
            [TargetNote(.warning, "This is an object file, not a linked program.", fix: "Pick the executable it was linked into.")]
        case .debugSymbols:
            [TargetNote(.warning, "This holds only debug symbols, no code to run.",
                        fix: "Pick the executable instead; its debug symbols are found next to it.")]
        case .core:
            [TargetNote(.warning, "This is a core dump; core files can't be opened yet.")]
        case .library:
            [TargetNote(.info, "A shared library: its symbols apply once a program loads it.")]
        case .executable, .other:
            []
        }
    }

    static func debugInfoNotes(_ info: BinaryInfo) -> [TargetNote] {
        var notes: [TargetNote] = []
        let name = (info.path as NSString).lastPathComponent
        if let dsym = info.dsym, dsym.uuidMatches == false {
            notes.append(TargetNote(.warning, "\((dsym.path as NSString).lastPathComponent) is from another build (UUID differs), so it is ignored.",
                                    fix: "Regenerate it: dsymutil \(name)"))
        }
        // Missing object files matter only when the debug map is what gets used.
        if let map = info.debugMap, map.missing > 0 {
            switch info.debugInfo {
            case .debugMap:
                notes.append(TargetNote(.info, "\(map.missing) of \(plural(map.objectFiles, "object file")) are gone; their source won't show."))
            case .none:
                let first = map.firstMissing.map { " (e.g. \(($0 as NSString).lastPathComponent))" } ?? ""
                notes.append(TargetNote(.warning, "The debug info lives in object files that are gone\(first).",
                                        fix: "Rebuild, or run dsymutil \(name) while the object files exist."))
                return notes
            default:
                break
            }
        }
        if let link = info.debugLink, link.foundPath == nil, info.debugInfo == .none {
            notes.append(TargetNote(.warning, "The debug info is in a separate file, \(link.name), which wasn't found.",
                                    fix: "Put \(link.name) next to the binary or in a .debug folder beside it."))
        }
        guard info.debugInfo == .none, info.kind != .core else { return notes }
        if info.hasSymbolTable {
            notes.append(TargetNote(.info, "No debug info: you get function names, but no source or variables.",
                                    fix: "Build with -g for source-level debugging."))
        } else {
            notes.append(TargetNote(.warning, "Stripped: no symbols, so code shows as bare addresses.",
                                    fix: "Debug an unstripped build, or build with -g and without strip."))
        }
        return notes
    }

    static func plural(_ n: Int, _ word: String) -> String {
        "\(n) \(word)\(n == 1 ? "" : "s")"
    }
}
