import SwiftUI

/// "Test Connection" label with an in-flight spinner.
struct TestConnectionLabel: View {
    let isTesting: Bool

    var body: some View {
        HStack(spacing: 6) {
            if isTesting {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: "checkmark.shield")
            }
            Text(isTesting ? "Testing…" : "Test Connection")
        }
    }
}

/// Red banner for the last failed connect attempt.
struct ConnectionErrorBanner: View {
    let message: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
            Text(message)
                .font(.system(size: 12.5))
                .textSelection(.enabled)
            Spacer()
        }
        .padding(12)
        .background(Color.red.opacity(0.14))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.red.opacity(0.4)))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}
