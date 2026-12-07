import SwiftUI
import AppKit
import DebuggerCore
import ConnectionUI
import DebuggerUI
import BackendMock
import BackendGDBMI3
import BackendLLDB

@main
struct ArcherApp: App {
    @State private var coordinator: AppCoordinator
    @State private var didAutoConnect: Bool = false
    private let autoConnectConfig: TargetConnectionConfig?

    init() {
        // A packaged .app gets its icon from Info.plist (AppIcon.icns) and doesn't ship SwiftPM's
        // resource bundle, where touching `Bundle.module` would crash; only `swift run` needs this.
        if Bundle.main.bundleURL.pathExtension != "app",
           let iconURL = Bundle.module.url(forResource: "AppIcon", withExtension: "png"),
           let icon = NSImage(contentsOf: iconURL) {
            NSApplication.shared.applicationIconImage = icon
        }

        // The registry must be complete before the store restores the saved backend, so read
        // `--mock` straight from the arguments rather than waiting for the full parse.
        let includeMock = CommandLine.arguments.contains(ConnectionCommandLine.mockFlag)
        let registry = BackendRegistry()
        Self.registerBackends(in: registry, logTraffic: false, includeMock: includeMock)

        let connection = ConnectionStore(registry: registry, defaults: .standard)
        let launch = LaunchArguments.resolve(CommandLine.arguments, registry: registry, base: connection.config)
        connection.use(launch.config)
        if launch.logTraffic {
            Self.registerBackends(in: registry, logTraffic: true, includeMock: includeMock)
        }
        self.autoConnectConfig = launch.autoConnect ? launch.config : nil

        _coordinator = State(initialValue: AppCoordinator(registry: registry, perspectives: Self.makePerspectives(),
                                                          connection: connection))
    }

    /// Registers the backends; `logTraffic` turns on their wire logs (`--log-traffic`) and
    /// `includeMock` adds the mock backend (`--mock`).
    private static func registerBackends(in registry: BackendRegistry, logTraffic: Bool, includeMock: Bool) {
        if includeMock {
            registry.register(MockBackend.descriptor)
        }
        registry.register(GDBMI3Backend.descriptor(logTraffic: logTraffic))
        registry.register(LLDBBackend.descriptor(logTraffic: logTraffic))
    }

    /// The workspace perspectives, in toolbar / View menu (⌘1…⌘9) order. Register more here.
    private static func makePerspectives() -> PerspectiveRegistry {
        PerspectiveRegistry.standard
    }

    var body: some Scene {
        WindowGroup("Archer") {
            AppRootView(coordinator: coordinator)
                .preferredColorScheme(.dark)
                .task {
                    // Ensure native foreground activation when launched via `swift run Archer`
                    NSApplication.shared.setActivationPolicy(.regular)
                    NSApplication.shared.activate(ignoringOtherApps: true)

                    if !didAutoConnect, let config = autoConnectConfig {
                        didAutoConnect = true
                        coordinator.start(config)
                    }
                }
        }
        .commands {
            AboutCommands()
            DebuggerCommands(store: coordinator.isSessionOpen ? coordinator.session : nil)
        }
    }
}
