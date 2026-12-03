import Foundation

public struct DisassemblyInstruction: Identifiable, Hashable, Sendable {
    public let id: Address
    public let address: Address
    public let opcodes: String
    public let mnemonic: String
    public let operands: String
    public let fullText: String
    public let functionName: String?
    public let functionOffset: Int?
    public let sourceFile: String?
    public let sourceLine: Int?
    public let comment: String?

    public init(
        address: Address,
        opcodes: String,
        fullText: String,
        functionName: String? = nil,
        functionOffset: Int? = nil,
        sourceFile: String? = nil,
        sourceLine: Int? = nil,
        comment: String? = nil
    ) {
        self.id = address
        self.address = address
        self.opcodes = opcodes
        self.fullText = fullText.trimmingCharacters(in: .whitespacesAndNewlines)

        let parts = self.fullText.split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
        self.mnemonic = parts.first.map(String.init) ?? ""
        self.operands = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespaces) : ""

        self.functionName = functionName
        self.functionOffset = functionOffset
        self.sourceFile = sourceFile
        self.sourceLine = sourceLine
        self.comment = comment
    }

    /// Splits operands into clickable tokens (registers, hex immediates, symbols).
    public var operandTokens: [String] {
        guard !operands.isEmpty else { return [] }
        var tokens: [String] = []
        var current = ""
        for ch in operands {
            if ch.isLetter || ch.isNumber || ch == "_" || ch == "." || ch == "$" || ch == "%" || ch == "#" {
                current.append(ch)
            } else {
                if !current.isEmpty {
                    tokens.append(current)
                    current = ""
                }
                tokens.append(String(ch))
            }
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens
    }
}

public struct DisassemblyItem: Identifiable, Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case sourceHeader(file: String, line: Int, text: String?)
        case instruction(DisassemblyInstruction)
    }

    public let id: String
    public let kind: Kind

    public init(sourceFile: String, line: Int, text: String? = nil) {
        self.id = "src:\(sourceFile):\(line)"
        self.kind = .sourceHeader(file: sourceFile, line: line, text: text)
    }

    public init(instruction: DisassemblyInstruction) {
        self.id = "ins:\(instruction.address.rawValue)"
        self.kind = .instruction(instruction)
    }
}

public enum BranchKind: Sendable, Equatable {
    case unconditional
    case conditional
    case call
}

public enum BranchEvaluation: Sendable, Equatable {
    case taken
    case notTaken
    case unknown
}

/// Visual gutter jump arrow computed by BranchAnalyzer (OllyDbg/x64dbg style).
public struct BranchArrow: Identifiable, Hashable, Sendable {
    public let id: String
    public let sourceAddress: Address
    public let targetAddress: Address
    public let sourceRow: Int
    public let targetRow: Int?
    public let lane: Int
    public let kind: BranchKind
    public let isBackward: Bool
    public let evaluation: BranchEvaluation

    public init(
        sourceAddress: Address,
        targetAddress: Address,
        sourceRow: Int,
        targetRow: Int?,
        lane: Int,
        kind: BranchKind,
        evaluation: BranchEvaluation
    ) {
        self.id = "\(sourceAddress.rawValue)->\(targetAddress.rawValue)"
        self.sourceAddress = sourceAddress
        self.targetAddress = targetAddress
        self.sourceRow = sourceRow
        self.targetRow = targetRow
        self.lane = lane
        self.kind = kind
        self.isBackward = targetAddress < sourceAddress
        self.evaluation = evaluation
    }
}

/// Configurable columns rendered by the Disassembly view.
public enum DisassemblyColumn: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case flow
    case address
    case opcodes
    case mnemonic
    case operands
    case documentation
    case comments

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .flow: return "Flow"
        case .address: return "Address"
        case .opcodes: return "Bytes"
        case .mnemonic: return "Mnemonic"
        case .operands: return "Operands"
        case .documentation: return "Documentation"
        case .comments: return "Comments"
        }
    }

    public static let defaultVisible: Set<DisassemblyColumn> = Set(allCases)

    /// Returns selected columns in canonical left-to-right order, ensuring at least one column stays visible.
    public static func orderedVisible(from selected: Set<DisassemblyColumn>) -> [DisassemblyColumn] {
        let filtered = allCases.filter { selected.contains($0) }
        return filtered.isEmpty ? [.mnemonic] : filtered
    }
}

/// Architecture-aware reference documentation for a disassembled machine instruction.
public struct InstructionDocumentation: Hashable, Sendable {
    public let mnemonic: String
    public let syntax: String
    public let summary: String
    public let details: String?

    public init(mnemonic: String, syntax: String, summary: String, details: String? = nil) {
        self.mnemonic = mnemonic
        self.syntax = syntax
        self.summary = summary
        self.details = details
    }

    /// Single-line combined display string.
    public var inlineText: String {
        "\(syntax) — \(summary)"
    }
}
