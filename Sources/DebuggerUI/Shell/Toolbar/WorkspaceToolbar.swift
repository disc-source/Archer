import SwiftUI
import DebuggerCore

/// Window toolbar: connection & navigation, execution controls + status, and workspace controls.
///
/// Pure toolbar content: renders a `ToolbarModel` and reports `ToolbarAction`s.
public struct WorkspaceToolbar: ToolbarContent {
    public let model: ToolbarModel
    public let onAction: (ToolbarAction) -> Void

    public init(model: ToolbarModel, onAction: @escaping (ToolbarAction) -> Void) {
        self.model = model
        self.onAction = onAction
    }

    public var body: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button { onAction(.connect) } label: {
                Label("Connect", systemImage: model.isConnected ? "bolt.horizontal.circle.fill" : "bolt.horizontal.circle")
            }
            .help("Connect / Load Another App (⌘⇧C)")

            Button { onAction(.back) } label: { Image(systemName: "chevron.left") }
                .disabled(!model.canGoBack)
                .help("Navigate Back (⌘[)")
            Button { onAction(.forward) } label: { Image(systemName: "chevron.right") }
                .disabled(!model.canGoForward)
                .help("Navigate Forward (⌘])")
        }

        ToolbarItemGroup(placement: .principal) {
            ExecutionControls(model: model.execution, onAction: onAction)
            SessionStatusBadge(model: model.badge)
            ActivityIndicator(model: model.activity)
        }

        ToolbarItemGroup(placement: .primaryAction) {
            if !model.archChoices.isEmpty {
                Menu {
                    ForEach(model.archChoices) { arch in
                        Button(arch.displayName) { onAction(.setArchitecture(arch)) }
                    }
                } label: {
                    Label(model.architectureName, systemImage: "cpu")
                }
                .help("Switch Target Architecture / CPU Mode")
            }

            if let kind = model.symbolLoad {
                SymbolsToolbarButton(kind: kind) { path, offset in
                    onAction(.loadSymbols(path: path, textOffset: offset))
                }
            }

            Picker("Perspective", selection: Binding(
                get: { model.perspectiveID },
                set: { onAction(.setPerspective($0)) }
            )) {
                ForEach(model.perspectives) { p in
                    Text(p.title).tag(p.id)
                }
            }
            .pickerStyle(.segmented)
            .fixedSize()
            .help("Switch Workspace Perspective (⌘1 … ⌘\(min(model.perspectives.count, 9)))")

            Button { onAction(.toggleCommandPalette) } label: {
                Image(systemName: "magnifyingglass")
            }
            .help("Command Palette (⌘K)")
        }
    }
}

/// "Symbols" button owning its popover visibility and form draft.
private struct SymbolsToolbarButton: View {
    let kind: SymbolLoadKind
    let onLoad: (_ path: String, _ textOffset: Address?) -> Void
    @State private var isPresented = false
    @State private var draft = SymbolLoadDraft()

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            Label("Symbols", systemImage: "doc.badge.gearshape")
        }
        .help(kind.help)
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            SymbolsPopover(
                kind: kind,
                draft: $draft,
                onLoad: { path, offset in
                    onLoad(path, offset)
                    isPresented = false
                },
                onCancel: { isPresented = false }
            )
        }
    }
}
