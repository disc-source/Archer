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
        if let iconURL = Bundle.module.url(forResource: "AppIcon", withExtension: "png"),
           let icon = NSImage(contentsOf: iconURL) {
            NSApplication.shared.applicationIconImage = icon
        }

        let registry = BackendRegistry()
        Self.registerBackends(in: registry, logTraffic: false)

        let debugStore = DebugStore(registry: registry, perspectives: Self.makePerspectives())
        let launch = LaunchArguments.resolve(CommandLine.arguments, registry: registry, base: debugStore.connection.config)
        debugStore.connection.use(launch.config)
        if launch.logTraffic {
            Self.registerBackends(in: registry, logTraffic: true)
        }
        self.autoConnectConfig = launch.autoConnect ? launch.config : nil

        _store = State(initialValue: debugStore)
    }

    /// Registers every backend; `logTraffic` turns on their wire logs (`--log-traffic`).
    private static func registerBackends(in registry: BackendRegistry, logTraffic: Bool) {
        registry.register(MockBackend.descriptor)
        registry.register(GDBMI3Backend.descriptor(logTraffic: logTraffic))
        registry.register(LLDBBackend.descriptor(logTraffic: logTraffic))
    }

    /// The workspace perspectives, in toolbar / View menu (⌘1…⌘9) order. Register more here.
    private static func makePerspectives() -> PerspectiveRegistry {
        PerspectiveRegistry.standard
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
