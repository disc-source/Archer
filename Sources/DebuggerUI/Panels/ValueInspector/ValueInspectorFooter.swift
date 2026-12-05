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
            StatusView(status: model.status)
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
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct StatusView: View {
    let status: ValueInspectorStatus

    var body: some View {
        switch status {
        case .value(let readout):
            Text(readout.label)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(.yellow)
            Text(readout.hexText)
            Text(readout.unsignedText)
            Text(readout.signedText)
            Text(readout.binaryText)
        case .programCounter(let text):
            Text(text)
                .foregroundStyle(.secondary)
        case .idle:
            Text(ValueInspectorStatus.idleText)
                .foregroundStyle(.secondary)
        }
    }
}

#if DEBUG
struct ValueInspectorFooter_Previews: PreviewProvider {
    static var previews: some View {
        VStack(spacing: 0) {
            ValueInspectorFooter(
                model: .make(selectedBytes: Data([0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff]), selectedLabel: "rax",
                             activePC: nil, highlightedToken: "rax", architecture: .x86_64),
                onAction: { print($0) }
            )
            ValueInspectorFooter(
                model: .make(selectedBytes: Data(), selectedLabel: "", activePC: Address(0xffff_8000_0010_2424),
                             highlightedToken: nil, architecture: .aarch64),
                onAction: { print($0) }
            )
            ValueInspectorFooter(
                model: .make(selectedBytes: Data(), selectedLabel: "", activePC: nil,
                             highlightedToken: nil, architecture: .x86_64),
                onAction: { print($0) }
            )
        }
        .frame(width: 800)
    }
}
#endif
