import SwiftUI

/// Fixed-width capsule with wire TX/RX LEDs and a loading / loaded / idle label.
struct ActivityIndicator: View {
    let model: ActivityModel

    var body: some View {
        HStack(spacing: 6) {
            // Wire TX / RX LEDs (request sent / response received)
            HStack(spacing: 3) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(model.txActive ? Color.cyan : Color.secondary.opacity(0.35))
                Image(systemName: "arrow.down")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(model.rxActive ? Color.green : Color.secondary.opacity(0.35))
            }
            .help("Debugger wire traffic: ↑ request sent, ↓ response received")

            Group {
                switch model.state {
                case .loading(let label):
                    HStack(spacing: 4) {
                        ProgressView()
                            .controlSize(.mini)
                        Text(label)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                case .loadedFlash:
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.green)
                        Text("Loaded")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.green)
                            .lineLimit(1)
                    }
                case .idle:
                    Text("Idle")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary.opacity(0.55))
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .frame(width: 132, height: 22, alignment: .leading)
        .background(Color.secondary.opacity(0.10))
        .clipShape(Capsule())
        .padding(.leading, 6)
        .padding(.trailing, 6)
        .animation(.easeOut(duration: 0.15), value: model.txActive)
        .animation(.easeOut(duration: 0.15), value: model.rxActive)
        .animation(.easeOut(duration: 0.15), value: isLoading)
        .animation(.easeOut(duration: 0.2), value: model.state == .loadedFlash)
    }

    private var isLoading: Bool {
        if case .loading = model.state { return true }
        return false
    }
}
