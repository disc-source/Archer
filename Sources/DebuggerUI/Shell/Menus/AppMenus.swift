import SwiftUI
import DebuggerCore

/// The app's Debug and View menus. Renders `AppMenusModel` and reports `AppMenuAction`s.
struct AppMenus: Commands {
    let model: AppMenusModel
    let onAction: (AppMenuAction) -> Void

    var body: some Commands {
        // Ahead of the window's Close (⌘W) in the File menu, so it takes ⌘W while enabled and
        // leaves it to Close otherwise.
        CommandGroup(after: .newItem) {
            Button("Close Source Tab") { onAction(.sourceTab(.closeActive)) }
                .keyboardShortcut("w", modifiers: [.command])
                .disabled(!model.canCloseSourceTab)
        }

        CommandMenu("Debug") {
            Button("Disconnect & Switch Backend") { onAction(.toolbar(.switchBackend)) }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(!model.isSessionOpen)

            Divider()

            Button(model.continueTitle) { onAction(.toolbar(.continue)) }
                .keyboardShortcut("r", modifiers: [.command])
                .disabled(!model.execution.canContinue)

            Button("Pause") { onAction(.toolbar(.interrupt)) }
                .keyboardShortcut(".", modifiers: [.command])
                .disabled(!model.execution.isRunning)

            Button("Stop Target") { onAction(.toolbar(.stop)) }
                .disabled(!model.execution.canStop)

            Divider()

            stepButton("Step Over (Source)", .stepOver(.sourceLine), key: "'", modifiers: [.command])
            stepButton("Step Into (Source)", .stepInto(.sourceLine), key: ";", modifiers: [.command])
            stepButton("Step Out", .stepOut, key: ";", modifiers: [.command, .shift])
            stepButton("Step Over Instruction (ni)", .stepOver(.instruction), key: "'", modifiers: [.command, .option])
            stepButton("Step Into Instruction (si)", .stepInto(.instruction), key: ";", modifiers: [.command, .option])
        }

        CommandMenu("View") {
            ForEach(model.perspectives) { perspective in
                let button = Button(perspective.menuTitle) {
                    onAction(.toolbar(.setPerspective(perspective.id)))
                }
                if let digit = perspective.shortcut {
                    button.keyboardShortcut(KeyEquivalent(Character(String(digit))), modifiers: [.command])
                } else {
                    button
                }
            }

            Divider()

            Menu("Disassembly Columns") {
                ForEach(model.columns, id: \.column) { item in
                    Toggle(
                        item.column.title,
                        isOn: Binding(
                            get: { item.isVisible },
                            set: { onAction(.disassembly(.setColumn(item.column, visible: $0))) }
                        )
                    )
                    .disabled(!item.isEnabled)
                }

                Divider()

                Button("Show All Columns") { onAction(.disassembly(.showAllColumns)) }
                Button("Reset Default Columns") { onAction(.disassembly(.resetColumns)) }
            }
            .disabled(!model.isSessionOpen)

            Divider()

            Button("Navigate Back") { onAction(.toolbar(.back)) }
                .keyboardShortcut("[", modifiers: [.command])
                .disabled(!model.canGoBack)
            Button("Navigate Forward") { onAction(.toolbar(.forward)) }
                .keyboardShortcut("]", modifiers: [.command])
                .disabled(!model.canGoForward)

            Divider()

            Button("Show Previous Source Tab") { onAction(.sourceTab(.previous)) }
                .keyboardShortcut("[", modifiers: [.command, .shift])
                .disabled(!model.canSwitchSourceTabs)
            Button("Show Next Source Tab") { onAction(.sourceTab(.next)) }
                .keyboardShortcut("]", modifiers: [.command, .shift])
                .disabled(!model.canSwitchSourceTabs)
        }
    }

    private func stepButton(_ title: String, _ action: ToolbarAction, key: KeyEquivalent, modifiers: EventModifiers) -> some View {
        Button(title) { onAction(.toolbar(action)) }
            .keyboardShortcut(key, modifiers: modifiers)
            .disabled(!model.execution.canStep)
    }
}
