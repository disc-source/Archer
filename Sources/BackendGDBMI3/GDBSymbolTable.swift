import Foundation
import DebuggerCore

/// Parses GDB's symbol listings into `SymbolInfo`s.
public enum GDBSymbolTable {
    /// Parses `maint print msymbols`: minimal (ELF) symbols with their addresses.
    ///
    /// ```
    /// Object file /path/vmlinux:
    ///
    /// [ 12] T 0xffff800000102400 mmu_map_range section .text  mmu.c
    /// [ 13] b 0xffff800000300000 boot_stack section .bss
    /// ```
    /// Function sizes are estimated as the distance to the next symbol in the same section,
    /// since msymbols does not report sizes.
    public static func parseMaintMsymbols(_ text: String) -> [SymbolInfo] {
        var symbols: [SymbolInfo] = []
        var module: String?
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("Object file "), line.hasSuffix(":") {
                let path = String(line.dropFirst("Object file ".count).dropLast())
                module = (path as NSString).lastPathComponent
                continue
            }
            guard line.hasPrefix("["), let close = line.firstIndex(of: "]") else { continue }
            let parts = line[line.index(after: close)...].split(whereSeparator: { $0.isWhitespace }).map(String.init)
            guard parts.count >= 3, parts[0].count == 1, let letter = parts[0].first,
                  let kind = kind(forTypeLetter: letter),
                  parts[1].hasPrefix("0x"), let address = Address(hexString: parts[1])
            else { continue }

            var nameParts = Array(parts[2...])
            var section: String?
            if let idx = nameParts.lastIndex(of: "section"), idx > 0, idx + 1 < nameParts.count {
                section = nameParts[idx + 1]
                nameParts = Array(nameParts[..<idx])
            }
            let name = nameParts.joined(separator: " ")
            guard !name.isEmpty else { continue }
            symbols.append(SymbolInfo(
                name: name, kind: kind, address: address,
                isGlobal: letter.isUppercase, section: section, module: module
            ))
        }
        return estimateFunctionSizes(symbols)
    }

    /// `T/t/W/w/i/I/S` name code; `D/d/B/b/R/r/V/v` name data. Absolute and unknown symbols are skipped.
    static func kind(forTypeLetter letter: Character) -> SymbolKind? {
        switch letter {
        case "T", "t", "W", "w", "i", "I", "S": return .function
        case "D", "d", "B", "b", "R", "r", "V", "v": return .variable
        default: return nil
        }
    }

    /// Gives each function without a size the distance to the next higher address in its
    /// module and section (an estimate; the last one in a section stays unsized).
    static func estimateFunctionSizes(_ symbols: [SymbolInfo]) -> [SymbolInfo] {
        struct GroupKey: Hashable { let module: String?; let section: String? }
        var starts: [GroupKey: [UInt64]] = [:]
        for symbol in symbols {
            starts[GroupKey(module: symbol.module, section: symbol.section), default: []].append(symbol.address.rawValue)
        }
        let sortedStarts = starts.mapValues { Array(Set($0)).sorted() }
        return symbols.map { symbol in
            guard symbol.kind == .function, symbol.size == nil,
                  let list = sortedStarts[GroupKey(module: symbol.module, section: symbol.section)]
            else { return symbol }
            let next = upperBound(of: symbol.address.rawValue, in: list)
            guard next < list.count else { return symbol }
            return symbol.withSize(list[next] - symbol.address.rawValue)
        }
    }

    /// Index of the first element greater than `value` in ascending `list`.
    private static func upperBound(of value: UInt64, in list: [UInt64]) -> Int {
        var low = 0, high = list.count
        while low < high {
            let mid = (low + high) / 2
            if list[mid] <= value { low = mid + 1 } else { high = mid }
        }
        return low
    }

    /// Source locations from a `-symbol-info-functions` / `-symbol-info-variables` result:
    /// `symbols={debug=[{fullname="…",symbols=[{line="36",name="f4",…}]}],nondebug=[…]}`.
    /// The first location seen for a name wins.
    public static func parseDebugLocations(_ results: [String: MI3Value]) -> [String: (file: String, line: Int)] {
        var locations: [String: (file: String, line: Int)] = [:]
        guard let files = results["symbols"]?["debug"]?.listValue else { return locations }
        for entry in files {
            guard let file = entry["fullname"]?.stringValue ?? entry["filename"]?.stringValue,
                  let list = entry["symbols"]?.listValue else { continue }
            for symbol in list {
                guard let name = symbol["name"]?.stringValue,
                      let line = symbol["line"]?.stringValue.flatMap({ Int($0) }),
                      locations[name] == nil else { continue }
                locations[name] = (file, line)
            }
        }
        return locations
    }

    /// Adds debug locations to the symbols of the same name and kind.
    public static func mergeDebugLocations(
        functions: [String: (file: String, line: Int)],
        variables: [String: (file: String, line: Int)],
        into symbols: [SymbolInfo]
    ) -> [SymbolInfo] {
        symbols.map { symbol in
            guard symbol.file == nil else { return symbol }
            let table = symbol.kind == .function ? functions : variables
            guard let location = table[symbol.name] else { return symbol }
            return symbol.withLocation(file: location.file, line: location.line)
        }
    }
}
