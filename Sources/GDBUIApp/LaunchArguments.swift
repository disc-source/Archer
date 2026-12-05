import Foundation
import DebuggerCore

struct LaunchArguments {
    var showHelp: Bool = false
    var backendID: String?
    var workingDirectory: String?
    var architecture: TargetArchitecture?
    var disassemblySyntax: DisassemblySyntax?
    var fixtureID: String?

    static let usage: String = """
    Usage: GDBUIApp [options]

    Backend Selection (auto-connects when --backend is provided; otherwise opens the connection window):
      -b, --backend <id>         Backend to connect with: mock

    Mock Backend Options:
          --fixture <id>         Mock fixture: aarch64-kernel-boot, x86_64-kernel-paging
          --arch <arch>          Target architecture: aarch64, x86_64, x86_32, x86_16, riscv64, arm32, auto
          --syntax <flavor>      x86 disassembly syntax: intel, att
          --cwd <dir>            Working directory / source search root

    General:
      -h, --help                 Show this help message and exit
    """

    static func parse(_ argv: [String]) -> LaunchArguments {
        var parsed = LaunchArguments()
        var i = 1 // skip executable path

        func nextValue(_ inlineValue: String?) -> String? {
            if let inlineValue { return inlineValue }
            guard i + 1 < argv.count else { return nil }
            i += 1
            return argv[i]
        }

        while i < argv.count {
            let raw = argv[i]
            let flag: String
            let inlineValue: String?
            if raw.hasPrefix("--"), let eq = raw.firstIndex(of: "=") {
                flag = String(raw[..<eq])
                inlineValue = String(raw[raw.index(after: eq)...])
            } else {
                flag = raw
                inlineValue = nil
            }

            switch flag {
            case "-h", "--help":
                parsed.showHelp = true

            case "-b", "--backend":
                if let val = nextValue(inlineValue) {
                    parsed.backendID = normalizeBackendID(val)
                }

            case "--cwd":
                parsed.workingDirectory = nextValue(inlineValue)

            case "--arch":
                if let val = nextValue(inlineValue) {
                    parsed.architecture = parseArchitecture(val)
                }

            case "--syntax":
                if let val = nextValue(inlineValue)?.lowercased() {
                    if val == "intel" { parsed.disassemblySyntax = .intel }
                    else if val == "att" || val == "at&t" { parsed.disassemblySyntax = .att }
                }

            case "--fixture":
                parsed.fixtureID = nextValue(inlineValue)

            default:
                break
            }

            i += 1
        }

        return parsed
    }

    func apply(to base: TargetConnectionConfig) -> TargetConnectionConfig {
        var config = base

        if let backendID {
            config.backendID = backendID
            if backendID == "mock" {
                config.transport = .mockFixture
            }
        }

        if let workingDirectory { config.workingDirectory = workingDirectory }
        if let fixtureID {
            config.fixtureID = fixtureID
            if architecture == nil {
                config.architecture = (fixtureID == "x86_64-kernel-paging") ? .x86_64 : .aarch64
            }
        }
        if let architecture { config.architecture = architecture }
        if let disassemblySyntax { config.disassemblySyntax = disassemblySyntax }

        return config
    }

    private static func normalizeBackendID(_ raw: String) -> String {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "mock":
            return "mock"
        default:
            return raw.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    private static func parseArchitecture(_ raw: String) -> TargetArchitecture {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch lower {
        case "auto", "unknown": return .unknown
        case "x86_32", "x86-32", "i386": return .x86_32
        case "x86_16", "x86-16", "i8086": return .x86_16
        default: return TargetArchitecture.fromGDBString(lower)
        }
    }
}
