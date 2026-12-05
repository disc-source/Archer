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
                registers: store.registers,
                changedNames: store.changedRegisterNames,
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
            if let reg = registers.first(where: { $0.name == name }) {
                inspectRegisterValue(reg)
            }
            highlightedToken = name
        case .followInHex(let address):
            followInHex(address)
        case .toggleFlag(let registerName, let bit):
            toggleFlagBit(registerName: registerName, bit: bit)
        case .write(let name, let hexValue):
            writeRegister(name: name, hexValue: hexValue)
        }
    }
}
