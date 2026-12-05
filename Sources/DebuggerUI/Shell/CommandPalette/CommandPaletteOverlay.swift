import SwiftUI

/// Cmd+K command palette overlay.
///
/// Pure view: shows `commands`, edits `query`, and reports the chosen command or a dismiss.
public struct CommandPaletteOverlay: View {
    public let commands: [PaletteCommand]
    @Binding public var query: String
    public let onRun: (PaletteCommand) -> Void
    public let onDismiss: () -> Void

    public init(commands: [PaletteCommand], query: Binding<String>, onRun: @escaping (PaletteCommand) -> Void, onDismiss: @escaping () -> Void) {
        self.commands = commands
        self._query = query
        self.onRun = onRun
        self.onDismiss = onDismiss
    }

    public var body: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)

            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Type a command or hex address (0x…)…", text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 14))
                        .onSubmit {
                            if let first = commands.first { onRun(first) }
                        }
                }
                .padding(12)

                Divider()

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(commands) { command in
                            Button {
                                onRun(command)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(command.title)
                                        .font(.system(size: 13, weight: .medium))
                                    Text(command.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .frame(maxHeight: 320)
            }
            .frame(width: 520)
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .shadow(radius: 20)
            .padding(.top, 70)
        }
        .onExitCommand(perform: onDismiss)
    }
}

#if DEBUG
struct CommandPaletteOverlay_Previews: PreviewProvider {
    static var previews: some View {
        CommandPaletteOverlay(
            commands: CommandPaletteModel.commands(query: "0x1000", perspectives: PerspectiveRegistry.standard.choices),
            query: .constant("0x1000"),
            onRun: { _ in },
            onDismiss: {}
        )
        .frame(width: 800, height: 500)
    }
}
#endif
