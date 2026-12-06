import Foundation
import DebuggerCore

/// Pure lookups and merges over disassembly item lists.
enum DisassemblyItemQueries {
    /// Instructions in display order.
    static func instructions(in items: [DisassemblyItem]) -> [DisassemblyInstruction] {
        items.compactMap {
            if case .instruction(let ins) = $0.kind { return ins }
            return nil
        }
    }

    /// The instruction at `address`, if listed.
    static func instruction(at address: Address, in items: [DisassemblyItem]) -> DisassemblyInstruction? {
        for item in items {
            if case .instruction(let ins) = item.kind, ins.address == address { return ins }
        }
        return nil
    }

    /// Source location of the instruction at `pc`, when the disassembly carries line info.
    static func sourceLocation(ofInstructionAt pc: Address, in items: [DisassemblyItem]) -> SourceLocation? {
        for ins in instructions(in: items) where ins.address == pc {
            if let file = ins.sourceFile, let line = ins.sourceLine {
                return SourceLocation(file: file, fullPath: file, line: line)
            }
        }
        return nil
    }

    /// First instruction generated from `line` of `activeFile`. Instructions without a file
    /// (or with no active file) match on line alone.
    static func instruction(forSourceLine line: Int, file activeFile: String?, in items: [DisassemblyItem]) -> DisassemblyInstruction? {
        instructions(in: items).first { ins in
            guard ins.sourceLine == line else { return false }
            if let activeFile, let insFile = ins.sourceFile {
                return SourceLocation(file: insFile, line: line).matches(filePath: activeFile)
            }
            return true
        }
    }

    /// Where to place the selection after loading a source file's disassembly: the first
    /// instruction for `line`, else the first instruction.
    static func anchorInstruction(forSourceLine line: Int?, in items: [DisassemblyItem]) -> DisassemblyInstruction? {
        let all = instructions(in: items)
        if let line, let match = all.first(where: { $0.sourceLine == line }) {
            return match
        }
        return all.first
    }

    /// Branch / call targets outside the loaded range, in arrow order, de-duplicated, capped at `limit`.
    static func missingBranchTargets(arrows: [BranchArrow], loaded items: [DisassemblyItem], limit: Int = 4) -> [Address] {
        let loadedAddresses = Set(instructions(in: items).map(\.address))
        var missing: [Address] = []
        var seen = Set<Address>()
        for arrow in arrows {
            let target = arrow.targetAddress
            if target.rawValue != 0, !loadedAddresses.contains(target), seen.insert(target).inserted {
                missing.append(target)
            }
            if missing.count >= limit { break }
        }
        return missing
    }

    /// Merges disassembly chunks into an address-ordered, de-duplicated sequence, keeping each
    /// instruction's preceding source header (repeated headers collapse).
    static func merge(_ blocks: [[DisassemblyItem]]) -> [DisassemblyItem] {
        var entries: [(address: Address, header: DisassemblyItem?, item: DisassemblyItem)] = []
        var seenAddresses = Set<Address>()

        for block in blocks {
            var pendingHeader: DisassemblyItem? = nil
            for item in block {
                switch item.kind {
                case .sourceHeader:
                    pendingHeader = item
                case .instruction(let ins):
                    if seenAddresses.insert(ins.address).inserted {
                        entries.append((ins.address, pendingHeader, item))
                    }
                    pendingHeader = nil
                }
            }
        }

        entries.sort { $0.address < $1.address }
        var result: [DisassemblyItem] = []
        result.reserveCapacity(entries.count * 2)
        var lastHeaderID: String? = nil
        for entry in entries {
            if let hdr = entry.header, hdr.id != lastHeaderID {
                result.append(hdr)
                lastHeaderID = hdr.id
            }
            result.append(entry.item)
        }
        return result
    }
}
