import SwiftUI
import DebuggerCore

/// The app's Debug and View menus. Renders `AppMenusModel` and reports `AppMenuAction`s.
struct AppMenus: Commands {
    let model: AppMenusModel
    let onAction: (AppMenuAction) -> Void

    var body: some Commands {
        CommandMenu("Debug") {
            Button("Connect / Switch Backend…") { onAction(.toolbar(.connect)) }
                .keyboardShortcut("c", modifiers: [.command, .shift])

            Divider()

            Button(model.continueTitle) { onAction(.toolbar(.continue)) }
                .keyboardShortcut("r", modifiers: [.command])
                .disabled(!model.execution.canContinue)

            Button("Pause") { onAction(.toolbar(.interrupt)) }
                .keyboardShortcut(".", modifiers: [.command])
                .disabled(!model.execution.isRunning)

            Button("Stop Debugging") { onAction(.toolbar(.stop)) }
                .disabled(!model.execution.canStop)

            Divider()

            stepButton("Step Over (Source)", .stepOver(.sourceLine), key: "'", modifiers: [.command])
            stepButton("Step Into (Source)", .stepInto(.sourceLine), key: ";", modifiers: [.command])
            stepButton("Step Out", .stepOut, key: ";", modifiers: [.command, .shift])
            stepButton("Step Over Instruction (ni)", .stepOver(.instruction), key: "'", modifiers: [.command, .option])
            stepButton("Step Into Instruction (si)", .stepInto(.instruction), key: ";", modifiers: [.command, .option])
        }

        CommandMenu("View") {
            Button("Command Palette…") { onAction(.toolbar(.toggleCommandPalette)) }
                .keyboardShortcut("k", modifiers: [.command])

            Divider()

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

            Divider()

            Button("Navigate Back") { onAction(.toolbar(.back)) }
                .keyboardShortcut("[", modifiers: [.command])
                .disabled(!model.canGoBack)
            Button("Navigate Forward") { onAction(.toolbar(.forward)) }
                .keyboardShortcut("]", modifiers: [.command])
                .disabled(!model.canGoForward)
        }
    }

    private func stepButton(_ title: String, _ action: ToolbarAction, key: KeyEquivalent, modifiers: EventModifiers) -> some View {
        Button(title) { onAction(.toolbar(action)) }
            .keyboardShortcut(key, modifiers: modifiers)
            .disabled(!model.execution.canStep)
    }
}
