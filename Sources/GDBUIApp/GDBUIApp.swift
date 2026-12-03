import SwiftUI
import AppKit
import DebuggerCore
import DebuggerUI
import BackendMock
import BackendGDBMI3

@main
struct GDBUIApp: App {
    @State private var store: DebugStore

    init() {
        let registry = BackendRegistry()
        registry.register(MockBackend.descriptor)
        registry.register(GDBMI3Backend.descriptor)
        _store = State(initialValue: DebugStore(registry: registry))
    }

    var body: some Scene {
        WindowGroup("gdb-ui") {
            MainWindowView(store: store)
                .preferredColorScheme(.dark)
                .task {
                    // Ensure native foreground activation when launched via `swift run GDBUIApp`
                    NSApplication.shared.setActivationPolicy(.regular)
                    NSApplication.shared.activate(ignoringOtherApps: true)

                    // Auto-connect to the built-in AArch64 QEMU Kernel Mock fixture so UI is immediately interactive
                    if store.status == .disconnected {
                        await store.connect(config: TargetConnectionConfig(
                            backendID: "mock",
                            transport: .mockFixture,
                            architecture: .aarch64,
                            fixtureID: "aarch64-kernel-boot"
                        ))
                    }
                }
        }
        .commands {
            CommandMenu("Debug") {
                Button("Connect / Switch Backend…") { store.isConnectionSheetPresented = true }
                    .keyboardShortcut("c", modifiers: [.command, .shift])

                Divider()

                Button("Continue") { store.continueExecution() }
                    .keyboardShortcut("r", modifiers: [.command])
                    .disabled(!store.status.isConnected)

                Button("Pause") { store.interrupt() }
                    .keyboardShortcut(".", modifiers: [.command])
                    .disabled(store.status != .running)

                Divider()

                Button("Step Over (Source)") { store.stepOver(granularity: .sourceLine) }
                    .keyboardShortcut("'", modifiers: [.command])
                    .disabled(!store.status.isPaused)

                Button("Step Into (Source)") { store.stepInto(granularity: .sourceLine) }
                    .keyboardShortcut(";", modifiers: [.command])
                    .disabled(!store.status.isPaused)

                Button("Step Over Instruction (ni)") { store.stepOver(granularity: .instruction) }
                    .keyboardShortcut("'", modifiers: [.command, .option])
                    .disabled(!store.status.isPaused)

                Button("Step Into Instruction (si)") { store.stepInto(granularity: .instruction) }
                    .keyboardShortcut(";", modifiers: [.command, .option])
                    .disabled(!store.status.isPaused)
            }

            CommandMenu("View") {
                Button("Command Palette…") { store.isCommandPalettePresented.toggle() }
                    .keyboardShortcut("k", modifiers: [.command])

                Divider()

                Button("Source-First Perspective") { store.perspective = .sourceFirst }
                    .keyboardShortcut("1", modifiers: [.command])
                Button("Hybrid Source + Disassembly") { store.perspective = .hybrid }
                    .keyboardShortcut("2", modifiers: [.command])
                Button("Low-Level 4-Pane Perspective") { store.perspective = .reversing }
                    .keyboardShortcut("3", modifiers: [.command])

                Divider()

                Button("Navigate Back") { store.navigateBack() }
                    .keyboardShortcut("[", modifiers: [.command])
                    .disabled(!store.navigationHistory.canGoBack)
                Button("Navigate Forward") { store.navigateForward() }
                    .keyboardShortcut("]", modifiers: [.command])
                    .disabled(!store.navigationHistory.canGoForward)
            }
        }
    }
}
