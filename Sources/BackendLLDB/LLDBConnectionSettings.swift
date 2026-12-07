import Foundation
import DebuggerCore

/// Discovers installed LLDB Debug Adapter (`lldb-dap`) binaries on macOS (Command Line Tools / Xcode / Homebrew).
public enum LLDBPathDetector {
    public static let candidatePaths = [
        "/Library/Developer/CommandLineTools/usr/bin/lldb-dap",
        "/Applications/Xcode.app/Contents/Developer/usr/bin/lldb-dap",
        "/opt/homebrew/opt/llvm/bin/lldb-dap",
        "/opt/homebrew/bin/lldb-dap",
        "/usr/local/opt/llvm/bin/lldb-dap",
        "/usr/local/bin/lldb-dap",
        "/usr/bin/lldb-dap"
    ]

    public static func discoverInstalledBinaries() -> [String] {
        ExecutableLocator.existing(candidatePaths)
    }

    public static func defaultPath() -> String {
        discoverInstalledBinaries().first ?? "/Library/Developer/CommandLineTools/usr/bin/lldb-dap"
    }
}

/// The LLDB (lldb-dap) backend's connection settings: the form fields and their typed values.
public struct LLDBConnectionSettings: Equatable, Sendable {
    public enum Field {
        public static let executablePath = ConnectionField(
            key: "executablePath", label: "Mach-O Executable (e.g. /path/to/hello)",
            kind: .path(ConnectionPathSpec(browseTitle: "Select Mach-O Executable")),
            defaultValue: .string(""),
            derives: [
                .parentDirectory(into: TargetConnectionConfig.CommonKey.workingDirectory),
                .adjacentDSYM(into: "dsymPath"),
            ],
            refresh: .derivations
        )
        public static let executableArgs = ConnectionField(
            key: "executableArgs", label: "Program Arguments (optional)", kind: .text, defaultValue: .string("")
        )
        public static let lldbBinaryPath = ConnectionField(
            key: "lldbBinaryPath", label: "lldb-dap Binary Path",
            kind: .path(ConnectionPathSpec(browseTitle: "Select lldb-dap Executable", detect: { LLDBPathDetector.discoverInstalledBinaries() })),
            defaultValue: .string(LLDBPathDetector.defaultPath())
        )
        public static let dsymPath = ConnectionField(
            key: "dsymPath", label: "dSYM Bundle (optional)",
            kind: .path(ConnectionPathSpec(selects: .fileOrBundle, browseTitle: "Select dSYM Bundle")),
            defaultValue: .string("")
        )
        public static let stopOnEntry = ConnectionField(
            key: "stopOnEntry", label: "Stop on entry (pause before running)", kind: .toggle, defaultValue: .bool(true)
        )
        /// With `stopOnEntry`, carries on from the loader's entry point to `main`, where the
        /// program's own source starts; stays at the entry point when there is no `main`.
        public static let stopAtMain = ConnectionField(
            key: "stopAtMain", label: "Run to main first (when stopping on entry)", kind: .toggle, defaultValue: .bool(true)
        )
        /// Functions to run to instead, comma-separated and tried in order; `/regex/` matches
        /// demangled names in the executable. Blank: chosen by the program's language.
        public static let runTo = ConnectionField(
            key: "runTo", label: "Run to (blank: by language, e.g. main, sort::main, /^app::main$/)",
            kind: .text, defaultValue: .string(""),
            visibleWhen: ConnectionCondition("stopAtMain", isOneOf: [.bool(true)])
        )
        /// The slice of a universal executable to debug (a `TargetArchitecture` raw value; empty
        /// for this Mac's own). Set from the connection form's slice picker; not a form row.
        public static let architectureSlice = ConnectionField(
            key: "architectureSlice", label: "Universal Binary Slice", kind: .text, defaultValue: .string(""),
            flag: "slice"
        )
        /// Program to launch when no executable is set (a symbol file chosen for GDB); not shown in the form.
        public static let symbolFilePath = ConnectionField(
            key: "symbolFilePath", label: "Symbol File", kind: .text, defaultValue: .string("")
        )
    }

    /// The form, in display order.
    public static let fields: [ConnectionField] = [
        Field.executablePath, Field.executableArgs, Field.dsymPath, .workingDirectory(), Field.lldbBinaryPath,
        Field.stopOnEntry, Field.stopAtMain, Field.runTo,
    ]

    public var executablePath: String
    public var executableArgs: String
    /// dSYM bundle (or the DWARF file inside one) added to the target before launch; trimmed, may be empty.
    public var dsymPath: String
    public var lldbBinaryPath: String
    public var stopOnEntry: Bool
    public var stopAtMain: Bool
    /// The "Run to" functions as entered; empty means choose by language.
    public var runTo: [String]
    public var symbolFilePath: String
    /// The universal-binary slice asked for, if any.
    public var architectureSlice: TargetArchitecture?

    public init(_ config: TargetConnectionConfig) {
        executablePath = config.string(Field.executablePath)
        executableArgs = config.string(Field.executableArgs)
        dsymPath = config.string(Field.dsymPath).trimmingCharacters(in: .whitespacesAndNewlines)
        lldbBinaryPath = config.string(Field.lldbBinaryPath)
        stopOnEntry = config.bool(Field.stopOnEntry)
        stopAtMain = config.bool(Field.stopAtMain)
        runTo = config.string(Field.runTo).split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        symbolFilePath = config.string(Field.symbolFilePath)
        architectureSlice = TargetArchitecture(rawValue: config.string(Field.architectureSlice))
    }

    /// What the connection form inspects: the executable, its dSYM and the slice to debug.
    public static let targetFiles = TargetFileSupport(
        formats: [.machO],
        programFieldKey: Field.executablePath.key,
        debugSymbolsFieldKey: Field.dsymPath.key,
        architectureSliceKey: Field.architectureSlice.key,
        firstStop: { config, language in LLDBConnectionSettings(config).firstStop(language: language) }
    )

    /// Where the session first pauses: nowhere without "Stop on entry", the entry point without
    /// "Run to main first", else the "Run to" functions or, when that is blank, the language's.
    public func firstStop(language: ProgramLanguage?) -> FirstStop {
        guard stopOnEntry else { return .none }
        guard stopAtMain else { return .entryPoint }
        if !runTo.isEmpty { return .functions(runTo, fromSetting: true) }
        return .functions((language ?? .c).entryFunctions, fromSetting: false)
    }

    /// The LLDB target triple for `arch`, when it names a slice LLDB can pick.
    public static func targetTriple(for arch: TargetArchitecture) -> String? {
        switch arch {
        case .aarch64: "arm64-apple-macosx"
        case .x86_64: "x86_64-apple-macosx"
        default: nil
        }
    }

    /// The program to launch: the executable, else the symbol file.
    public var programPath: String {
        let exe = executablePath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !exe.isEmpty { return exe }
        return symbolFilePath.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
