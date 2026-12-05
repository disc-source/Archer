import SwiftUI

/// Fixed-width capsule showing the target title and session/stop status.
struct SessionStatusBadge: View {
    let model: SessionBadgeModel

    private var color: Color {
        switch model.tone {
        case .signal, .error: return .red
        case .paused: return .orange
        case .running: return .green
        case .idle: return .secondary
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(model.title)
                .font(.system(size: 11.5, weight: .medium))
                .lineLimit(1)
                .truncationMode(.tail)
            Text("· \(model.detail)")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(width: 215, height: 22, alignment: .leading)
        .background(color.opacity(0.14))
        .clipShape(Capsule())
        .help(model.helpText)
    }
}
