import Foundation
import DebuggerCore

/// Complete input for the source canvas.
public struct SourceCanvasModel: Equatable, Sendable {
    public let filePath: String
    public let lines: [String]
    /// 1-based line of the program counter; nil when the PC is in another file.
    public let activeLine: Int?
    /// 1-based line selected by the user or synced from disassembly.
    public let highlightedLine: Int?
    /// 1-based lines that carry a breakpoint dot in the gutter.
    public let breakpointLines: Set<Int>
    /// Inline "ghost" annotations keyed by 1-based line.
    public let inlineValues: [Int: String]
    /// Variable hover evaluation is only possible while the target is paused.
    public let isHoverEnabled: Bool
    /// Changes whenever cached hover values become stale (new stop, frame, thread, file or locals).
    public let hoverContextKey: String

    public static let empty = SourceCanvasModel(
        filePath: "", lines: [], activeLine: nil, highlightedLine: nil,
        breakpointLines: [], inlineValues: [:], isHoverEnabled: false, hoverContextKey: ""
    )

    public init(
        filePath: String,
        lines: [String],
        activeLine: Int?,
        highlightedLine: Int?,
        breakpointLines: Set<Int>,
        inlineValues: [Int: String] = [:],
        isHoverEnabled: Bool = false,
        hoverContextKey: String = ""
    ) {
        self.filePath = filePath
        self.lines = lines
        self.activeLine = activeLine
        self.highlightedLine = highlightedLine
        self.breakpointLines = breakpointLines
        self.inlineValues = inlineValues
        self.isHoverEnabled = isHoverEnabled
        self.hoverContextKey = hoverContextKey
    }

    public static func make(
        activeFile: String?,
        pcFile: String?,
        lines: [String],
        pcLine: Int?,
        highlightedLine: Int?,
        breakpoints: [Breakpoint],
        disassembly: [DisassemblyItem],
        locals: [VariableNode],
        isPaused: Bool,
        activePC: Address?,
        frameIndex: Int,
        threadID: String?
    ) -> SourceCanvasModel {
        let viewingPC = isViewingPCFile(activeFile: activeFile, pcFile: pcFile)
        return SourceCanvasModel(
            filePath: activeFile ?? "",
            lines: lines,
            activeLine: viewingPC ? pcLine : nil,
            highlightedLine: highlightedLine,
            breakpointLines: breakpointLines(activeFile: activeFile, breakpoints: breakpoints, disassembly: disassembly),
            inlineValues: inlineValues(viewingPCFile: viewingPC, pcLine: pcLine, locals: locals),
            isHoverEnabled: isPaused,
            hoverContextKey: hoverContextKey(activePC: activePC, frameIndex: frameIndex, threadID: threadID,
                                             activeFile: activeFile, locals: locals)
        )
    }

    /// True when the open file is the one the program counter is in.
    public static func isViewingPCFile(activeFile: String?, pcFile: String?) -> Bool {
        activeFile != nil && activeFile == pcFile
    }

    /// Lines in `activeFile` with a breakpoint: source breakpoints whose location matches the file,
    /// plus address breakpoints mapped back to source through the loaded disassembly.
    public static func breakpointLines(
        activeFile: String?,
        breakpoints: [Breakpoint],
        disassembly: [DisassemblyItem]
    ) -> Set<Int> {
        guard let activeFile else { return [] }
        var lines = Set<Int>()
        for bp in breakpoints {
            if let loc = bp.location, loc.matches(filePath: activeFile) {
                lines.insert(loc.line)
            } else if let addr = bp.address {
                for item in disassembly {
                    if case .instruction(let ins) = item.kind,
                       ins.address == addr,
                       let line = ins.sourceLine,
                       let insFile = ins.sourceFile,
                       SourceLocation(file: insFile, line: line).matches(filePath: activeFile) {
                        lines.insert(line)
                    }
                }
            }
        }
        return lines
    }

    /// Up to three locals summarised on the PC line, e.g. `[42: "i=1, n=10, p=0x0"]`.
    public static func inlineValues(viewingPCFile: Bool, pcLine: Int?, locals: [VariableNode]) -> [Int: String] {
        guard viewingPCFile, let pcLine, !locals.isEmpty else { return [:] }
        let summary = locals.prefix(3).map { "\($0.name)=\($0.value)" }.joined(separator: ", ")
        return [pcLine: summary]
    }

    public static func hoverContextKey(
        activePC: Address?, frameIndex: Int, threadID: String?, activeFile: String?, locals: [VariableNode]
    ) -> String {
        "\(activePC?.rawValue ?? 0):\(frameIndex):\(threadID ?? ""):\(activeFile ?? ""):\(locals.hashValue)"
    }
}

/// User intents emitted by the source canvas. Lines are 1-based.
public enum SourceCanvasAction: Hashable, Sendable {
    case toggleBreakpoint(line: Int)
    case selectLine(line: Int)
    case addWatch(expression: String)
}

// MARK: - Pure helpers used by SourceNSView

/// Geometry rules for the canvas that do not depend on AppKit.
enum SourceCanvasLayout {
    /// Gutter is sized for at least 3 digits, growing for 4+/5+ digit files.
    static func gutterDigitCount(lineCount: Int) -> Int {
        max(3, String(max(1, lineCount)).count)
    }

    /// Longest line in characters, capped so huge minified files don't explode the scroll width.
    static func maxLineLength(_ lines: [String], cap: Int = 400) -> Int {
        min(cap, lines.reduce(0) { max($0, $1.count) })
    }

    /// 0-based row under a vertical position, or nil when outside the file.
    static func row(atY y: CGFloat, rowHeight: CGFloat, lineCount: Int) -> Int? {
        let row = Int(y / rowHeight)
        return (row >= 0 && row < lineCount) ? row : nil
    }
}

/// Text shown by the right-click menu.
struct SourceContextMenuModel: Equatable {
    let line: Int
    let breakpointTitle: String
    /// nil when there is no expression under the cursor or watches are unsupported.
    let watchTitle: String?

    init(line: Int, hasBreakpoint: Bool, expression: String?, canAddWatch: Bool) {
        self.line = line
        self.breakpointTitle = hasBreakpoint ? "Remove Breakpoint (Line \(line))" : "Add Breakpoint (Line \(line))"
        self.watchTitle = (canAddWatch ? expression : nil).map { "Add Watch for \"\($0)\"" }
    }
}

/// Text sections of the floating hover card for an evaluated expression.
struct SourceHoverCardContent: Equatable {
    static let valueLimit = 240

    let expression: String
    let value: String
    /// Dereferenced value, present only when non-empty.
    let dereferenced: String?
    /// Address, present only when non-empty.
    let address: String?
    /// Type name, present only when non-empty.
    let typeName: String?

    init(result: EvalResult) {
        expression = result.expression
        value = Self.truncated(result.value)
        dereferenced = result.dereferencedValue.flatMap { $0.isEmpty ? nil : Self.truncated($0) }
        address = result.address.flatMap { $0.isEmpty ? nil : $0 }
        typeName = result.typeName.flatMap { $0.isEmpty ? nil : $0 }
    }

    static func truncated(_ s: String) -> String {
        s.count > valueLimit ? String(s.prefix(valueLimit)) + "…" : s
    }
}
