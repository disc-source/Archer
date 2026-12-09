import Foundation
import DebuggerCore

// MARK: - View models

/// Everything the source canvas renders, already decided. The view never sees breakpoints,
/// locals, `EvalResult`, the language or the syntax/hover engines; it asks `document` for
/// highlighted spans and hover targets, and `contextMenu(line:target:)` for the menu.
public struct SourceCanvasViewModel: Hashable, Sendable {
    public let document: SourceDocumentViewModel
    /// 1-based line of the program counter; nil when the PC is in another file.
    public let activeLine: Int?
    /// 1-based line selected by the user or synced from disassembly.
    public let highlightedLine: Int?
    /// 1-based lines that carry a breakpoint dot in the gutter.
    public let breakpointLines: Set<Int>
    /// Inline "ghost" text drawn after the code, keyed by 1-based line.
    public let inlineAnnotations: [Int: String]
    /// Variable hover evaluation is only possible while the target is paused.
    public let isHoverEnabled: Bool
    /// Changes whenever cached hover values become stale (new stop, frame, thread, file or locals).
    public let hoverContextKey: String
    /// The context menu offers "Add Watch".
    public let canAddWatch: Bool

    public init(
        document: SourceDocumentViewModel,
        activeLine: Int? = nil,
        highlightedLine: Int? = nil,
        breakpointLines: Set<Int> = [],
        inlineAnnotations: [Int: String] = [:],
        isHoverEnabled: Bool = false,
        hoverContextKey: String = "",
        canAddWatch: Bool = true
    ) {
        self.document = document
        self.activeLine = activeLine
        self.highlightedLine = highlightedLine
        self.breakpointLines = breakpointLines
        self.inlineAnnotations = inlineAnnotations
        self.isHoverEnabled = isHoverEnabled
        self.hoverContextKey = hoverContextKey
        self.canAddWatch = canAddWatch
    }

    public static let empty = SourceCanvasViewModel(document: SourceDocumentViewModel(path: "", lines: []))

    /// Right-click menu for a 1-based line, with the expression under the pointer if any.
    public func contextMenu(line: Int, target: SourceHoverTarget?) -> [SourceMenuEntry] {
        var entries: [SourceMenuEntry] = [
            .item(title: breakpointLines.contains(line) ? "Remove Breakpoint (Line \(line))" : "Add Breakpoint (Line \(line))",
                  action: .toggleBreakpoint(line: line))
        ]
        if canAddWatch, let expression = target?.expression {
            entries.append(.item(title: "Add Watch for \"\(expression)\"", action: .addWatch(expression: expression)))
        }
        entries.append(.separator)
        if document.lines.indices.contains(line - 1) {
            entries.append(.item(title: "Copy Line", action: .copyToPasteboard(document.lines[line - 1])))
        }
        return entries
    }
}

/// The open file's text with its per-line analysis: syntax spans and hover targets.
///
/// Analysis runs on demand, one line at a time, and is remembered: the canvas only asks for
/// visible lines, so large files stay cheap. Two documents are equal when path and text are.
public final class SourceDocumentViewModel: Hashable, @unchecked Sendable {
    public let path: String
    public let lines: [String]
    private let language: SourceLanguage

    private let lock = NSLock()
    private var spansByRow: [Int: [SourceSpan]] = [:]

    public init(path: String, lines: [String]) {
        self.path = path
        self.lines = lines
        self.language = SourceLanguage.detect(fromPath: path)
    }

    /// Syntax-coloured spans of a 0-based row; text outside every span is plain.
    public func spans(atRow row: Int) -> [SourceSpan] {
        guard lines.indices.contains(row) else { return [] }
        lock.lock()
        defer { lock.unlock() }
        if let cached = spansByRow[row] { return cached }
        let spans = SourceSyntaxHighlighter.tokenize(line: lines[row], language: language)
            .map { SourceSpan(range: $0.range, style: SourceTokenStyle($0.kind)) }
        spansByRow[row] = spans
        return spans
    }

    /// The variable or member expression under a UTF-16 offset of a 0-based row, if any.
    public func hoverTarget(atRow row: Int, utf16Offset: Int) -> SourceHoverTarget? {
        guard lines.indices.contains(row),
              let match = SourceHoverExpression.match(in: lines[row], atUTF16Offset: utf16Offset, language: language)
        else { return nil }
        return SourceHoverTarget(row: row, range: match.range, expression: match.expression)
    }

    public static func == (lhs: SourceDocumentViewModel, rhs: SourceDocumentViewModel) -> Bool {
        lhs === rhs || (lhs.path == rhs.path && lhs.lines == rhs.lines)
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(path)
        hasher.combine(lines.count)
    }
}

/// A coloured piece of a source line.
public struct SourceSpan: Equatable, Sendable {
    /// UTF-16 range within the line.
    public let range: NSRange
    public let style: SourceTokenStyle
}

/// Colour role of a source span.
public enum SourceTokenStyle: Equatable, Sendable {
    case plain, keyword, type, string, number, comment, preprocessor, attribute, functionCall

    init(_ kind: SyntaxTokenKind) {
        switch kind {
        case .plain: self = .plain
        case .keyword: self = .keyword
        case .type: self = .type
        case .string: self = .string
        case .number: self = .number
        case .comment: self = .comment
        case .preprocessor: self = .preprocessor
        case .attribute: self = .attribute
        case .functionCall: self = .functionCall
        }
    }
}

/// An expression the pointer can hover for its value.
public struct SourceHoverTarget: Equatable, Sendable {
    /// 0-based row.
    public let row: Int
    /// UTF-16 range of the hovered identifier, used to anchor the hover card.
    public let range: NSRange
    /// Expression sent for evaluation.
    public let expression: String
}

public enum SourceMenuEntry: Equatable, Sendable {
    case item(title: String, action: SourceCanvasAction)
    case separator
}

/// Text sections of the floating hover card for an evaluated expression.
public struct SourceHoverCardViewModel: Equatable, Sendable {
    static let valueLimit = 240

    public let expression: String
    public let value: String
    /// Dereferenced value, present only when non-empty.
    public let dereferenced: String?
    /// Address, present only when non-empty.
    public let address: String?
    /// Type name, present only when non-empty.
    public let typeName: String?

    public init(result: EvalResult) {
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

/// User intents emitted by the source canvas. Lines are 1-based.
public enum SourceCanvasAction: Hashable, Sendable {
    case toggleBreakpoint(line: Int)
    case selectLine(line: Int)
    case addWatch(expression: String)
    case copyToPasteboard(String)
}

// MARK: - Building from models

extension SourceCanvasViewModel {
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
        threadID: String?,
        frameLocation: SourceLocation? = nil,
        canAddWatch: Bool = true
    ) -> SourceCanvasViewModel {
        let viewingPC = isViewingPCFile(activeFile: activeFile, pcFile: pcFile)
        let valuesLine = localsLine(activeFile: activeFile, viewingPCFile: viewingPC, pcLine: pcLine,
                                    frameIndex: frameIndex, frameLocation: frameLocation)
        return SourceCanvasViewModel(
            document: SourceDocumentViewModel(path: activeFile ?? "", lines: lines),
            activeLine: viewingPC ? pcLine : nil,
            highlightedLine: highlightedLine,
            breakpointLines: breakpointLines(activeFile: activeFile, breakpoints: breakpoints, disassembly: disassembly),
            inlineAnnotations: inlineValues(line: valuesLine, locals: locals).mapValues { "   // " + $0 },
            isHoverEnabled: isPaused,
            hoverContextKey: hoverContextKey(activePC: activePC, frameIndex: frameIndex, threadID: threadID,
                                             activeFile: activeFile, locals: locals),
            canAddWatch: canAddWatch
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

    /// The line in `activeFile` that the locals belong to: the selected frame's line when its source
    /// location is known (nil if that is in another file), otherwise the PC line for the innermost frame.
    /// The locals are always the selected frame's, so they must never be drawn on another frame's line.
    public static func localsLine(
        activeFile: String?, viewingPCFile: Bool, pcLine: Int?, frameIndex: Int, frameLocation: SourceLocation?
    ) -> Int? {
        if let frameLocation {
            guard let activeFile, frameLocation.matches(filePath: activeFile) else { return nil }
            return frameLocation.line
        }
        return viewingPCFile && frameIndex == 0 ? pcLine : nil
    }

    /// Up to three locals summarised on `line`, e.g. `[42: "i=1, n=10, p=0x0"]`.
    public static func inlineValues(line: Int?, locals: [VariableNode]) -> [Int: String] {
        guard let line, !locals.isEmpty else { return [:] }
        let summary = locals.prefix(3).map { "\($0.name)=\($0.value)" }.joined(separator: ", ")
        return [line: summary]
    }

    public static func hoverContextKey(
        activePC: Address?, frameIndex: Int, threadID: String?, activeFile: String?, locals: [VariableNode]
    ) -> String {
        "\(activePC?.rawValue ?? 0):\(frameIndex):\(threadID ?? ""):\(activeFile ?? ""):\(locals.hashValue)"
    }
}

// MARK: - Pure helpers used by SourceNSView

/// Geometry rules for the canvas that do not depend on AppKit.
enum SourceCanvasLayout {
    /// Line to bring into view when the model changes from `old` to `new`: the highlighted line
    /// (a selected frame or a synced instruction) or else the PC line, when either of them changed,
    /// or when a different file is shown. Nil when nothing the view should follow has moved.
    static func scrollTarget(from old: SourceCanvasViewModel, to new: SourceCanvasViewModel) -> Int? {
        let moved = old.activeLine != new.activeLine || old.highlightedLine != new.highlightedLine
            || old.document.path != new.document.path
        guard moved, let line = new.highlightedLine ?? new.activeLine, line > 0 else { return nil }
        return line
    }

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
