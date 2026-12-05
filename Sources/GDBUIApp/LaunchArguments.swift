import Foundation
import DebuggerCore

/// Applies the command line to the saved connection settings. The options come from the
/// registered backends' connection fields (`ConnectionCommandLine`), the same data the
/// connection form renders.
enum LaunchArguments {
    struct Launch {
        let config: TargetConnectionConfig
        /// Connect at launch: `--backend` was given.
        let autoConnect: Bool
        /// Log backend wire traffic: `--log-traffic` was given.
        let logTraffic: Bool
    }

    /// Prints usage and exits for `--help`; prints the error and exits with status 2 for a bad option.
    static func resolve(_ argv: [String], registry: BackendRegistry, base: TargetConnectionConfig) -> Launch {
        let commandLine = ConnectionCommandLine(descriptors: registry.allDescriptors())
        let executable = argv.first.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "GDBUIApp"
        do {
            let options = try commandLine.parse(Array(argv.dropFirst()), defaultBackendID: base.backendID)
            if options.showHelp {
                print(commandLine.usage(executable: executable))
                Foundation.exit(0)
            }
            return Launch(config: options.apply(to: base), autoConnect: options.backendID != nil, logTraffic: options.logTraffic)
        } catch {
            FileHandle.standardError.write(Data("\(executable): \(error.localizedDescription)\nRun '\(executable) --help' for the options.\n".utf8))
            Foundation.exit(2)
        }
    }
}
