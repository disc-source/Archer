import SwiftUI
import Observation
import DebuggerCore

/// Store adapter for the command palette: owns the query text and runs commands on the store.
public struct CommandPaletteContainer: View {
    @Bindable var store: DebugStore
    @State private var query = ""

    public init(store: DebugStore) {
        self.store = store
    }

    public var body: some View {
        CommandPaletteOverlay(
            commands: CommandPaletteModel.commands(query: query, perspectives: store.perspectives.choices),
            query: $query,
            onRun: { command in
                store.handle(command)
                store.isCommandPalettePresented = false
            },
            onDismiss: { store.isCommandPalettePresented = false }
        )
    }
}

extension DebugStore {
    /// Runs a command chosen in the palette.
    public func handle(_ command: PaletteCommand) {
        switch command {
        case .perspective(let perspective): selectPerspective(perspective.id)
        case .stepOverInstruction: stepOver(granularity: .instruction)
        case .stepIntoInstruction: stepInto(granularity: .instruction)
        case .toggleMixedMode: disassembly.toggleMixedMode()
        case .toggleDocumentationColumn: disassembly.toggleColumn(.documentation)
        case .toggleBytesColumn: disassembly.toggleColumn(.opcodes)
        case .resetColumns: disassembly.resetColumns()
        case .monitorInfoMem:
            reveal(.qemuMonitor)
            console.executeMonitor("info mem")
        case .monitorSystemReset: console.executeMonitor("system_reset")
        case .connect: isConnectionSheetPresented = true
        case .jumpDisassembly(let address): followInDisassembly(address)
        case .inspectHex(let address): followInHex(address)
        }
    }
}
