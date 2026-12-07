import SwiftUI
import AppKit
import DebuggerCore

/// Scrolling, auto-following list of styled console rows; shared by Console and QEMU Monitor.
struct ConsoleLogView: View {
    let rows: [ConsoleRowModel]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(rows) { row in
                        Text(ConsoleTheme.attributedText(from: row.spans))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 2)
                            .padding(.horizontal, 6)
                            .background(ConsoleTheme.rowBackground(for: row.stream))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                            .id(row.id)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
            }
            .background(ConsoleTheme.background)
            .onChange(of: rows.last?.id) { _, lastID in
                if let lastID {
                    proxy.scrollTo(lastID, anchor: .bottom)
                }
            }
        }
    }
}

/// Console colors and token styling.
enum ConsoleTheme {
    static let background = Color(nsColor: NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.11, alpha: 1.0))

    static func rowBackground(for stream: ConsoleStream) -> Color {
        switch stream {
        case .log:      return Color.white.opacity(0.025)
        case .wire:     return Color.clear
        case .monitor:  return Color.purple.opacity(0.06)
        case .target:   return Color.green.opacity(0.05)
        case .debugger: return Color.clear
        }
    }

    static func attributedText(from spans: [StyledLogSpan]) -> AttributedString {
        var result = AttributedString()
        for span in spans {
            var part = AttributedString(span.text)
            part.font = .system(size: 11.5, weight: fontWeight(for: span.kind), design: .monospaced)
            part.foregroundColor = color(for: span.kind)
            result.append(part)
        }
        return result
    }

    static func fontWeight(for kind: LogTokenKind) -> Font.Weight {
        switch kind {
        case .badgeDebugger, .badgeMonitor, .badgeTarget, .badgeSystem,
             .directionOut, .directionIn, .directionErr, .prompt, .command,
             .statusOK, .statusWarn, .statusError:
            return .semibold
        default:
            return .regular
        }
    }

    static func color(for kind: LogTokenKind) -> Color {
        switch kind {
        case .plain:         return Color(white: 0.88)
        case .timestamp:     return Color(white: 0.48)
        case .badgeDebugger: return Color(red: 0.35, green: 0.82, blue: 0.96)
        case .badgeMonitor:  return Color(red: 0.72, green: 0.58, blue: 0.98)
        case .badgeTarget:   return Color(red: 0.45, green: 0.86, blue: 0.52)
        case .badgeSystem:   return Color(red: 0.96, green: 0.76, blue: 0.36)
        case .directionOut:  return Color(red: 0.45, green: 0.72, blue: 1.00)
        case .directionIn:   return Color(red: 0.42, green: 0.88, blue: 0.56)
        case .directionErr:  return Color(red: 1.00, green: 0.42, blue: 0.42)
        case .prompt:        return Color(red: 0.38, green: 0.84, blue: 0.98)
        case .command:       return Color.white
        case .statusOK:      return Color(red: 0.38, green: 0.88, blue: 0.50)
        case .statusWarn:    return Color(red: 0.98, green: 0.75, blue: 0.30)
        case .statusError:   return Color(red: 1.00, green: 0.44, blue: 0.44)
        case .key:           return Color(red: 0.46, green: 0.82, blue: 0.94)
        case .string:        return Color(red: 0.56, green: 0.86, blue: 0.58)
        case .number:        return Color(red: 0.84, green: 0.64, blue: 0.98)
        case .address:       return Color(red: 0.98, green: 0.84, blue: 0.44)
        case .boolean:       return Color(red: 0.52, green: 0.74, blue: 1.00)
        case .nullValue:     return Color(white: 0.52)
        case .punctuation:   return Color(white: 0.50)
        case .dimmed:        return Color(white: 0.64)
        }
    }
}
