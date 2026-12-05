import SwiftUI
import DebuggerCore

/// Pure view: renders a `CallStackAndCoresPanelModel` and reports `CallStackAndCoresPanelAction`s.
public struct CallStackAndCoresPanel: View {
    let model: CallStackAndCoresPanelModel
    let onAction: (CallStackAndCoresPanelAction) -> Void

    public init(model: CallStackAndCoresPanelModel, onAction: @escaping (CallStackAndCoresPanelAction) -> Void) {
        self.model = model
        self.onAction = onAction
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Call Stack & vCPUs")
                    .font(.headline)
                Spacer()
                if let label = model.coreCountLabel {
                    Text(label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)

            Divider()

            List {
                if !model.threads.isEmpty {
                    Section("Threads / QEMU vCPUs") {
                        ForEach(model.threads) { row in
                            ThreadRow(row: row)
                                .onTapGesture { onAction(.selectThread(id: row.id)) }
                        }
                    }
                }

                Section("Call Stack") {
                    ForEach(model.frames) { row in
                        FrameRow(row: row)
                            .onTapGesture { onAction(.selectFrame(level: row.level)) }
                    }
                }
            }
            .listStyle(.sidebar)
        }
    }
}

private struct ThreadRow: View {
    let row: ThreadRowModel

    var body: some View {
        HStack {
            Image(systemName: row.isCurrent ? "cpu.fill" : "cpu")
                .foregroundStyle(row.isCurrent ? Color.accentColor : Color.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.name)
                    .font(.system(size: 12, weight: row.isCurrent ? .semibold : .regular))
                if let detail = row.detail {
                    Text(detail)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .contentShape(Rectangle())
    }
}

private struct FrameRow: View {
    let row: FrameRowModel

    var body: some View {
        HStack(spacing: 8) {
            Text(row.levelLabel)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(row.isSelected ? Color.yellow : Color.secondary)
                .frame(width: 24, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.functionName)
                    .font(.system(size: 12, weight: row.isSelected ? .semibold : .regular, design: .monospaced))
                HStack(spacing: 6) {
                    Text(row.addressText)
                    if let loc = row.locationText {
                        Text("· \(loc)")
                    }
                }
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}

#if DEBUG
struct CallStackAndCoresPanel_Previews: PreviewProvider {
    static var previews: some View {
        CallStackAndCoresPanel(
            model: CallStackAndCoresPanelModel(
                threads: [
                    ThreadRowModel(id: "1", name: "CPU#0", detail: "do_idle · 0xffff8000100a2f40", isCurrent: true),
                    ThreadRowModel(id: "2", name: "CPU#1", detail: "schedule · 0xffff80001009c1a8")
                ],
                frames: [
                    FrameRowModel(level: 0, functionName: "do_idle", addressText: "0xffff8000100a2f40", locationText: "idle.c:262", isSelected: true),
                    FrameRowModel(level: 1, functionName: "cpu_startup_entry", addressText: "0xffff8000100a3210")
                ]
            ),
            onAction: { print($0) }
        )
        .frame(width: 340, height: 320)
    }
}
#endif
