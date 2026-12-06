import Foundation
import DebuggerCore

/// Parses LLDB's `image list` / `image dump symtab` output.
public enum LLDBSymbolTable {
    /// The first module path in `image list -f` output (the main executable).
    ///
    /// `[  0] /path/to/a.out`
    public static func mainModulePath(fromImageList output: String) -> String? {
        for line in output.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("["), let close = trimmed.firstIndex(of: "]") else { continue }
            let path = trimmed[trimmed.index(after: close)...].trimmingCharacters(in: .whitespaces)
            if !path.isEmpty { return path }
        }
        return nil
    }

    /// Parses `image dump symtab`. `Code` rows become functions and `Data` rows variables;
    /// other types (source files, trampolines, …) are skipped.
    ///
    /// ```
    /// Symtab, file = /path/a.out, num_symbols = 7:
    /// Index   UserID DSX Type            File Address/Value Load Address       Size               Flags      Name
    /// ------- ------ --- --------------- ------------------ ------------------ ------------------ ---------- ------
    /// [    2]      6 D X Code            0x0000000100000410 0x0000000100000410 0x000000000000002c 0x000f0000 add
    /// ```
    /// Columns are sliced at the header's offsets, since the load address may be blank.
    public static func parseSymtab(_ output: String) -> [SymbolInfo] {
        var symbols: [SymbolInfo] = []
        var module: String?
        var columns: Columns?
        for line in output.components(separatedBy: .newlines) {
            if line.hasPrefix("Symtab, file = ") {
                let rest = line.dropFirst("Symtab, file = ".count)
                let path = rest.range(of: ", num_symbols").map { String(rest[..<$0.lowerBound]) } ?? String(rest)
                module = (path as NSString).lastPathComponent
                continue
            }
            if line.hasPrefix("Index "), line.contains(" Type ") {
                columns = Columns(header: line)
                continue
            }
            guard let columns, line.hasPrefix("["), let row = columns.row(line) else { continue }
            let kind: SymbolKind
            switch row.type {
            case "Code": kind = .function
            case "Data": kind = .variable
            default: continue
            }
            guard let address = Address(hexString: row.loadAddress) ?? Address(hexString: row.fileAddress),
                  !row.name.isEmpty else { continue }
            let size = UInt64(row.size.replacingOccurrences(of: "0x", with: ""), radix: 16)
            symbols.append(SymbolInfo(
                name: row.name, kind: kind, address: address,
                size: size.flatMap { $0 > 0 ? $0 : nil },
                isGlobal: row.flags.contains("X"), module: module
            ))
        }
        return symbols
    }

    /// Character offsets of the symtab columns, read from the header line.
    struct Columns {
        let dsx: Int, type: Int, fileAddress: Int, loadAddress: Int, size: Int, flags: Int, name: Int

        init?(header: String) {
            func offset(_ title: String) -> Int? {
                header.range(of: title).map { header.distance(from: header.startIndex, to: $0.lowerBound) }
            }
            guard let dsx = offset("DSX"), let type = offset("Type"), let fileAddress = offset("File Address"),
                  let loadAddress = offset("Load Address"), let size = offset("Size"),
                  let flags = offset("Flags"), let name = offset("Name")
            else { return nil }
            self.dsx = dsx; self.type = type; self.fileAddress = fileAddress
            self.loadAddress = loadAddress; self.size = size; self.flags = flags; self.name = name
        }

        struct Row {
            let flags: String, type: String, fileAddress: String, loadAddress: String, size: String, name: String
        }

        func row(_ line: String) -> Row? {
            let chars = Array(line)
            guard chars.count > name else { return nil }
            func field(_ from: Int, _ to: Int) -> String {
                guard from < chars.count else { return "" }
                return String(chars[from..<min(to, chars.count)]).trimmingCharacters(in: .whitespaces)
            }
            return Row(
                flags: field(dsx, type),
                type: field(type, fileAddress),
                fileAddress: field(fileAddress, loadAddress),
                loadAddress: field(loadAddress, size),
                size: field(size, flags),
                name: field(name, chars.count)
            )
        }
    }
}
