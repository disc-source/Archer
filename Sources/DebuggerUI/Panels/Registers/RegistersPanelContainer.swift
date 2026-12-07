import SwiftUI
import Observation
import DebuggerCore

/// Store adapter: derives the panel model from `DebugStore` and routes intents back to it.
public struct RegistersPanelContainer: View {
    @Bindable var store: DebugStore
    @State private var filter: RegisterGroup? = nil

    public init(store: DebugStore) {
        self.store = store
    }

    public var body: some View {
        RegistersPanel(
            model: .make(
                registers: store.registers.values,
                changedNames: store.registers.changedNames,
                architecture: store.architecture,
                filter: filter
            ),
            filter: $filter,
            onAction: { store.handle($0) }
        )
    }
}

extension DebugStore {
    /// Routes intents emitted by `RegistersPanel`.
    public func handle(_ action: RegistersPanelAction) {
        switch action {
        case .select(let name):
            if let reg = registers.values.first(where: { $0.name == name }),
               let bytes = RegistersStore.inspectorBytes(for: reg) {
                memory.inspect(.register(reg.name), bytes: bytes)
            }
            disassembly.highlight(token: name)
        case .followInHex(let address):
            followInHex(address)
        case .toggleFlag(let registerName, let bit):
            registers.toggleFlag(registerName: registerName, bit: bit)
        case .write(let name, let hexValue):
            registers.write(name: name, hexValue: hexValue)
        }
    }
}
