import SwiftUI
import AppKit
import DebuggerCore
import DebuggerUI
import BackendMock
import BackendGDBMI3
import BackendLLDB

@main
struct GDBUIApp: App {
    @State private var store: DebugStore
    @State private var didAutoConnect: Bool = false
    private let autoConnectConfig: TargetConnectionConfig?

    init() {
        let cli = LaunchArguments.parse(CommandLine.arguments)
        if cli.showHelp {
            print(LaunchArguments.usage)
            Foundation.exit(0)
        }

        if let iconURL = Bundle.module.url(forResource: "AppIcon", withExtension: "png"),
           let icon = NSImage(contentsOf: iconURL) {
            NSApplication.shared.applicationIconImage = icon
        }

        let registry = BackendRegistry()
        registry.register(MockBackend.descriptor)
        registry.register(GDBMI3Backend.descriptor)
        registry.register(LLDBBackend.descriptor)

        let debugStore = DebugStore(registry: registry)
        let mergedConfig = cli.apply(to: debugStore.connection.config)
        debugStore.connection.use(mergedConfig)

        if cli.backendID != nil {
            self.autoConnectConfig = mergedConfig
        } else {
            self.autoConnectConfig = nil
        }

        _store = State(initialValue: debugStore)
    }

    var body: some Scene {
        WindowGroup("gdb-ui") {
            MainWindowView(store: store)
                .preferredColorScheme(.dark)
                .task {
                    // Ensure native foreground activation when launched via `swift run GDBUIApp`
                    NSApplication.shared.setActivationPolicy(.regular)
                    NSApplication.shared.activate(ignoringOtherApps: true)

                    if !didAutoConnect, let config = autoConnectConfig {
                        didAutoConnect = true
                        await store.connect(config: config)
                    }
                }
        }
        .commands {
            DebuggerCommands(store: store)
        }
    }
}
