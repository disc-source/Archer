import SwiftUI
import DebuggerCore

/// Pure view: renders a `ValueInspectorFooterModel` and reports `ValueInspectorFooterAction`s.
public struct ValueInspectorFooter: View {
    let model: ValueInspectorFooterModel
    let onAction: (ValueInspectorFooterAction) -> Void

    public init(model: ValueInspectorFooterModel, onAction: @escaping (ValueInspectorFooterAction) -> Void) {
        self.model = model
        self.onAction = onAction
    }

    public var body: some View {
        HStack(spacing: 14) {
            StatusView(status: model.status, onAction: onAction)
            Spacer()
            if let highlight = model.highlightText {
                Button(highlight) { onAction(.clearHighlight) }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.yellow)
            }
            Text(model.architectureName)
                .foregroundStyle(.secondary)
        }
        .font(.system(size: 11, design: .monospaced))
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct StatusView: View {
    let status: ValueInspectorStatus
    let onAction: (ValueInspectorFooterAction) -> Void

    var body: some View {
        switch status {
        case .value(let readout):
            HStack(spacing: 4) {
                Text(readout.label)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(.yellow)
                Button { onAction(.clearValue) } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("Stop inspecting \(readout.label) and show the PC")
            }
            WidthMenu(readout: readout, onAction: onAction)
            if readout.isStale {
                Text("last read")
                    .foregroundStyle(.orange)
                    .help("Not re-read since it was selected: its panel is hidden or no longer holds it")
            }
            Group {
                Text(readout.hexText)
                Text(readout.unsignedText)
                Text(readout.signedText)
                if let float = readout.floatText { Text(float) }
                Text(readout.binaryText)
            }
            .foregroundStyle(readout.isStale ? .secondary : .primary)
            .textSelection(.enabled)
        case .programCounter(let text):
            Text(text)
                .foregroundStyle(.secondary)
        case .idle:
            Text(ValueInspectorStatus.idleText)
                .foregroundStyle(.secondary)
        }
    }
}

private struct WidthMenu: View {
    let readout: ValueReadout
    let onAction: (ValueInspectorFooterAction) -> Void

    var body: some View {
        Menu(readout.width.title) {
            ForEach(ValueWidth.allCases, id: \.self) { width in
                Button {
                    onAction(.setWidth(width))
                } label: {
                    if width == readout.width {
                        Label(width.title, systemImage: "checkmark")
                    } else {
                        Text(width.title)
                    }
                }
                .disabled(!readout.availableWidths.contains(width))
            }
            Divider()
            Button("Pointer Width") { onAction(.setWidth(nil)) }
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("How many bytes to decode")
    }
}

#if DEBUG
struct ValueInspectorFooter_Previews: PreviewProvider {
    static var previews: some View {
        VStack(spacing: 0) {
            ValueInspectorFooter(
                model: .preview(inspected: .register("rax"), snapshot: Data(repeating: 0xff, count: 8),
                                activePC: nil, highlightedToken: "rax", architecture: .x86_64),
                onAction: { print($0) }
            )
            ValueInspectorFooter(
                model: .preview(inspected: nil, snapshot: Data(), activePC: Address(0xffff_8000_0010_2424),
                                highlightedToken: nil, architecture: .aarch64),
                onAction: { print($0) }
            )
            ValueInspectorFooter(
                model: .preview(inspected: nil, snapshot: Data(), activePC: nil,
                                highlightedToken: nil, architecture: .x86_64),
                onAction: { print($0) }
            )
        }
        .frame(width: 1000)
    }
}

private extension ValueInspectorFooterModel {
    static func preview(inspected: InspectedValue?, snapshot: Data, activePC: Address?,
                        highlightedToken: String?, architecture: TargetArchitecture) -> ValueInspectorFooterModel {
        .make(inspected: inspected, snapshot: snapshot, width: nil, registers: [], hexChunk: nil, stackChunk: nil,
              sources: .all, activePC: activePC, highlightedToken: highlightedToken, architecture: architecture)
    }
}
#endif
