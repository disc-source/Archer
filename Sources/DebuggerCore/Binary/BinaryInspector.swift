import Foundation

/// Reads just enough of a Mach-O or ELF file to tell what a debugger will get from it: format,
/// architecture, symbols and where the debug info lives. Reads headers, load commands, section
/// tables and the Mach-O symbol table at their offsets; never the whole file.
public enum BinaryInspector {
    /// Most `N_OSO` object files checked on disk; larger debug maps are sampled up to this.
    static let maxObjectFileChecks = 4000
    /// Most symbol-table entries scanned.
    static let maxSymbolsScanned = 500_000

    /// Inspects `path`. `dsymPath` is a dSYM given explicitly (else one next to the binary is
    /// looked for); `preferring` picks the slice of a universal binary (else this Mac's
    /// architecture, else the first). Nil when the file can't be opened.
    public static func inspect(
        path: String,
        dsymPath: String? = nil,
        preferring: TargetArchitecture? = nil,
        fileManager fm: FileManager = .default
    ) -> BinaryInfo? {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let file = FileReader(path: trimmed) else { return nil }
        guard let magic = file.bytes(at: 0, count: 8), magic.count >= 4 else {
            return BinaryInfo(path: trimmed, format: .unknown)
        }
        if magic.starts(with: [0x7F, 0x45, 0x4C, 0x46]) {
            return ELF.inspect(file, path: trimmed, fileManager: fm)
        }
        let be = ByteView(magic, littleEndian: false)
        let le = ByteView(magic, littleEndian: true)
        switch (be.u32(0), le.u32(0)) {
        case (MachO.fatMagic?, _), (MachO.fatMagic64?, _):
            return MachO.inspectUniversal(file, path: trimmed, dsymPath: dsymPath, preferring: preferring, fileManager: fm)
                ?? BinaryInfo(path: trimmed, format: .unknown)
        case (_, MachO.magic64?), (_, MachO.magic32?):
            return MachO.inspectThin(file, path: trimmed, dsymPath: dsymPath, fileManager: fm)
        default:
            return BinaryInfo(path: trimmed, format: .unknown)
        }
    }

    /// The UUIDs of every slice of the Mach-O at `path` (a dSYM's DWARF file, typically).
    public static func machOUUIDs(atPath path: String) -> [String] {
        guard let file = FileReader(path: path) else { return [] }
        return MachO.sliceOffsets(file).compactMap { MachO.parseSlice(file, at: $0)?.uuid }
    }
}

// MARK: - Mach-O

enum MachO {
    static let magic64: UInt32 = 0xFEEDFACF
    static let magic32: UInt32 = 0xFEEDFACE
    static let fatMagic: UInt32 = 0xCAFEBABE
    static let fatMagic64: UInt32 = 0xCAFEBABF

    static let lcSegment: UInt32 = 0x1
    static let lcSymtab: UInt32 = 0x2
    static let lcSegment64: UInt32 = 0x19
    static let lcUUID: UInt32 = 0x1B

    static let mhObject: UInt32 = 0x1
    static let mhExecute: UInt32 = 0x2
    static let mhCore: UInt32 = 0x4
    static let mhDylib: UInt32 = 0x6
    static let mhBundle: UInt32 = 0x8
    static let mhDSYM: UInt32 = 0xA
    static let mhPIE: UInt32 = 0x200000

    static let nStab: UInt8 = 0xE0
    static let nTypeMask: UInt8 = 0x0E
    static let nSect: UInt8 = 0x0E
    static let nOSO: UInt8 = 0x66

    /// One parsed slice.
    struct Slice {
        var architecture: TargetArchitecture
        var kind: BinaryKind
        var uuid: String?
        var isPIE: Bool
        var hasEmbeddedDWARF: Bool
        var definedSymbols: Int
        var objectFiles: [String]
        var language: ProgramLanguage? = nil
    }

    static func architecture(cpuType: UInt32) -> TargetArchitecture {
        switch cpuType {
        case 0x0100_000C: .aarch64      // CPU_TYPE_ARM64
        case 0x0100_0007: .x86_64       // CPU_TYPE_X86_64
        case 0x0000_0007: .x86_32       // CPU_TYPE_X86
        case 0x0000_000C: .arm32        // CPU_TYPE_ARM
        default: .unknown
        }
    }

    /// Fat-header entries: (architecture, offset of the slice).
    static func fatEntries(_ file: FileReader) -> [(TargetArchitecture, UInt64)]? {
        guard let head = file.bytes(at: 0, count: 8) else { return nil }
        let view = ByteView(head, littleEndian: false)
        guard let magic = view.u32(0), let count = view.u32(4), count > 0, count < 32 else { return nil }
        let is64 = magic == fatMagic64
        let entrySize = is64 ? 32 : 20
        guard let table = file.bytes(at: 8, count: Int(count) * entrySize) else { return nil }
        let entries = ByteView(table, littleEndian: false)
        var out: [(TargetArchitecture, UInt64)] = []
        for i in 0..<Int(count) {
            let base = i * entrySize
            guard let cpu = entries.u32(base) else { return nil }
            let offset = is64 ? entries.u64(base + 8) : entries.u32(base + 8).map(UInt64.init)
            guard let offset else { return nil }
            out.append((architecture(cpuType: cpu), offset))
        }
        return out
    }

    /// The offset of every slice: the fat entries, or 0 for a thin file.
    static func sliceOffsets(_ file: FileReader) -> [UInt64] {
        if let head = file.bytes(at: 0, count: 4), let m = ByteView(head, littleEndian: false).u32(0),
           m == fatMagic || m == fatMagic64 {
            return fatEntries(file)?.map(\.1) ?? []
        }
        return [0]
    }

    static func inspectThin(_ file: FileReader, path: String, dsymPath: String?, fileManager fm: FileManager) -> BinaryInfo {
        guard let slice = parseSlice(file, at: 0) else { return BinaryInfo(path: path, format: .machO) }
        return info(for: slice, format: .machO, slices: [slice.architecture], path: path, dsymPath: dsymPath, fileManager: fm)
    }

    static func inspectUniversal(_ file: FileReader, path: String, dsymPath: String?, preferring: TargetArchitecture?,
                                 fileManager fm: FileManager) -> BinaryInfo? {
        guard let entries = fatEntries(file), !entries.isEmpty else { return nil }
        let archs = entries.map(\.0)
        let pick = entries.first { $0.0 == preferring && preferring != .unknown }
            ?? entries.first { $0.0 == TargetArchitecture.host }
            ?? entries[0]
        guard let slice = parseSlice(file, at: pick.1) else {
            return BinaryInfo(path: path, format: .machOUniversal, architecture: pick.0, slices: archs)
        }
        return info(for: slice, format: .machOUniversal, slices: archs, path: path, dsymPath: dsymPath, fileManager: fm)
    }

    static func info(for slice: Slice, format: BinaryFormat, slices: [TargetArchitecture], path: String,
                     dsymPath: String?, fileManager fm: FileManager) -> BinaryInfo {
        BinaryInfo(
            path: path,
            format: format,
            kind: slice.kind,
            architecture: slice.architecture,
            slices: slices,
            uuid: slice.uuid,
            isPIE: slice.isPIE,
            hasSymbolTable: slice.definedSymbols > 0,
            hasEmbeddedDWARF: slice.hasEmbeddedDWARF,
            dsym: slice.kind == .debugSymbols ? nil : findDSYM(for: path, explicit: dsymPath, uuid: slice.uuid, fileManager: fm),
            debugMap: debugMapStatus(slice.objectFiles, fileManager: fm),
            language: slice.language
        )
    }

    /// Parses the slice starting at `base`: header, load commands and symbol table.
    static func parseSlice(_ file: FileReader, at base: UInt64) -> Slice? {
        guard let head = file.bytes(at: base, count: 32) else { return nil }
        let h = ByteView(head, littleEndian: true)
        guard let magic = h.u32(0), magic == magic64 || magic == magic32,
              let cpu = h.u32(4), let fileType = h.u32(12), let ncmds = h.u32(16),
              let sizeofcmds = h.u32(20), let flags = h.u32(24) else { return nil }
        let is64 = magic == magic64
        let headerSize: UInt64 = is64 ? 32 : 28

        var slice = Slice(
            architecture: architecture(cpuType: cpu),
            kind: kind(fileType: fileType),
            uuid: nil,
            isPIE: flags & mhPIE != 0,
            hasEmbeddedDWARF: false,
            definedSymbols: 0,
            objectFiles: []
        )
        guard sizeofcmds > 0, sizeofcmds < 16 << 20,
              let cmds = file.bytes(at: base + headerSize, count: Int(sizeofcmds)) else { return slice }
        let c = ByteView(cmds, littleEndian: true)
        var offset = 0
        var symtab: (symoff: UInt32, nsyms: UInt32, stroff: UInt32, strsize: UInt32)?
        for _ in 0..<ncmds {
            guard let cmd = c.u32(offset), let size = c.u32(offset + 4), size >= 8 else { break }
            switch cmd {
            case lcUUID:
                if let raw = c.slice(offset + 8, 16) { slice.uuid = uuidString(raw) }
            case lcSegment64, lcSegment:
                if segmentHasDWARF(c, at: offset, is64: cmd == lcSegment64) { slice.hasEmbeddedDWARF = true }
            case lcSymtab:
                if let so = c.u32(offset + 8), let ns = c.u32(offset + 12), let st = c.u32(offset + 16), let ss = c.u32(offset + 20) {
                    symtab = (so, ns, st, ss)
                }
            default:
                break
            }
            offset += Int(size)
        }
        if let symtab {
            scanSymbols(file, base: base, is64: is64, symtab: symtab, into: &slice)
        }
        return slice
    }

    static func kind(fileType: UInt32) -> BinaryKind {
        switch fileType {
        case mhExecute: .executable
        case mhDylib, mhBundle: .library
        case mhObject: .object
        case mhDSYM: .debugSymbols
        case mhCore: .core
        default: .other
        }
    }

    /// Whether a segment command holds a `__DWARF,__debug_info` section. Linked images (a
    /// dSYM's DWARF file) put it in a `__DWARF` segment; object files in their one unnamed
    /// segment, so each section's own segment name is checked.
    static func segmentHasDWARF(_ c: ByteView, at offset: Int, is64: Bool) -> Bool {
        let nsectsAt = offset + (is64 ? 64 : 48)
        let sectionsAt = offset + (is64 ? 72 : 56)
        let sectionSize = is64 ? 80 : 68
        guard let nsects = c.u32(nsectsAt) else { return false }
        for i in 0..<Int(min(nsects, 256)) {
            let at = sectionsAt + i * sectionSize
            if c.cString(at, max: 16) == "__debug_info", c.cString(at + 16, max: 16) == "__DWARF" { return true }
        }
        return false
    }

    /// Counts defined (non-stab) symbols and collects `N_OSO` object-file paths.
    static func scanSymbols(_ file: FileReader, base: UInt64, is64: Bool,
                            symtab: (symoff: UInt32, nsyms: UInt32, stroff: UInt32, strsize: UInt32),
                            into slice: inout Slice) {
        let entrySize = is64 ? 16 : 12
        let count = Int(min(symtab.nsyms, UInt32(BinaryInspector.maxSymbolsScanned)))
        guard count > 0, let table = file.bytes(at: base + UInt64(symtab.symoff), count: count * entrySize) else { return }
        let t = ByteView(table, littleEndian: true)
        // The string table is read once if reasonably small, else per object file.
        let strings = symtab.strsize <= 64 << 20
            ? file.bytes(at: base + UInt64(symtab.stroff), count: Int(symtab.strsize)).map { ByteView($0, littleEndian: true) }
            : nil
        slice.language = strings.flatMap { ProgramLanguage.detect(stringTable: $0.data) }
        var seen = Set<String>()
        for i in 0..<count {
            let at = i * entrySize
            guard let strx = t.u32(at), let type = t.u8(at + 4) else { break }
            if type & nStab != 0 {
                guard type == nOSO, seen.count < BinaryInspector.maxObjectFileChecks, strx > 0, strx < symtab.strsize else { continue }
                let name = strings?.cString(Int(strx), max: 4096)
                    ?? file.bytes(at: base + UInt64(symtab.stroff) + UInt64(strx), count: 4096)
                        .flatMap { ByteView($0, littleEndian: true).cString(0, max: 4096) }
                if let name, !name.isEmpty, seen.insert(name).inserted {
                    slice.objectFiles.append(name)
                }
            } else if type & nTypeMask == nSect {
                if let strx = strings.flatMap({ $0.cString(Int(strx), max: 32) }), strx == "__mh_execute_header" { continue }
                slice.definedSymbols += 1
            }
        }
    }

    /// Checks the object files on disk. `lib.a(foo.o)` is checked as `lib.a`.
    static func debugMapStatus(_ objectFiles: [String], fileManager fm: FileManager) -> DebugMapStatus? {
        guard !objectFiles.isEmpty else { return nil }
        var missing = 0
        var firstMissing: String?
        for name in objectFiles {
            var path = name
            if path.hasSuffix(")"), let open = path.lastIndex(of: "(") { path = String(path[..<open]) }
            if !fm.fileExists(atPath: path) {
                missing += 1
                if firstMissing == nil { firstMissing = name }
            }
        }
        return DebugMapStatus(objectFiles: objectFiles.count, missing: missing, firstMissing: firstMissing)
    }

    /// The dSYM given, else one beside the binary; with whether its UUIDs include `uuid`.
    static func findDSYM(for path: String, explicit: String?, uuid: String?, fileManager fm: FileManager) -> DSYMMatch? {
        let given = explicit?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let candidates = given.isEmpty
            ? ConnectionDerivation.dsymCandidates(for: URL(fileURLWithPath: path).standardizedFileURL).map(\.path)
            : [given]
        guard let found = candidates.first(where: { fm.fileExists(atPath: $0) }) else { return nil }
        let dsymUUIDs = dwarfFiles(in: found, fileManager: fm).flatMap(BinaryInspector.machOUUIDs(atPath:))
        guard let uuid, !dsymUUIDs.isEmpty else { return DSYMMatch(path: found, uuidMatches: nil) }
        return DSYMMatch(path: found, uuidMatches: dsymUUIDs.contains(uuid))
    }

    /// The DWARF files of a `.dSYM` bundle, or the path itself when it is a file.
    static func dwarfFiles(in path: String, fileManager fm: FileManager) -> [String] {
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: path, isDirectory: &isDir) else { return [] }
        guard isDir.boolValue else { return [path] }
        let dir = (path as NSString).appendingPathComponent("Contents/Resources/DWARF")
        let names = (try? fm.contentsOfDirectory(atPath: dir)) ?? []
        return names.sorted().map { (dir as NSString).appendingPathComponent($0) }
    }

    static func uuidString(_ raw: Data) -> String {
        let hex = raw.map { String(format: "%02X", $0) }.joined()
        let parts = [hex.prefix(8), hex.dropFirst(8).prefix(4), hex.dropFirst(12).prefix(4),
                     hex.dropFirst(16).prefix(4), hex.dropFirst(20)]
        return parts.joined(separator: "-")
    }
}

// MARK: - ELF

enum ELF {
    static let etRel: UInt16 = 1
    static let etExec: UInt16 = 2
    static let etDyn: UInt16 = 3
    static let etCore: UInt16 = 4
    static let shtNobits: UInt32 = 8

    static func architecture(machine: UInt16, is64: Bool) -> TargetArchitecture {
        switch machine {
        case 3: .x86_32          // EM_386
        case 62: .x86_64         // EM_X86_64
        case 183: .aarch64       // EM_AARCH64
        case 40: .arm32          // EM_ARM
        case 243: is64 ? .riscv64 : .unknown  // EM_RISCV
        default: .unknown
        }
    }

    struct Section {
        let name: String
        let type: UInt32
        let offset: UInt64
        let size: UInt64
    }

    static func inspect(_ file: FileReader, path: String, fileManager fm: FileManager) -> BinaryInfo {
        guard let ident = file.bytes(at: 0, count: 64), ident.count >= 52 else {
            return BinaryInfo(path: path, format: .elf)
        }
        let is64 = ident[ident.startIndex + 4] == 2
        let littleEndian = ident[ident.startIndex + 5] != 2
        let h = ByteView(ident, littleEndian: littleEndian)
        let type = h.u16(16) ?? 0
        let arch = architecture(machine: h.u16(18) ?? 0, is64: is64)
        let sections = sectionHeaders(file, header: h, is64: is64, littleEndian: littleEndian)
        let names = Set(sections.map(\.name))
        let hasText = sections.contains { $0.name == ".text" && $0.type != shtNobits }
        let hasDebugInfo = sections.contains { ($0.name == ".debug_info" || $0.name == ".zdebug_info") && $0.type != shtNobits }

        var kind: BinaryKind
        switch type {
        case etExec: kind = .executable
        // PIE executables and shared objects are both ET_DYN; only executables carry .interp.
        // (A static-pie reads as a library here; the kind only words the summary.)
        case etDyn: kind = names.contains(".interp") ? .executable : .library
        case etRel: kind = .object
        case etCore: kind = .core
        default: kind = .other
        }
        if hasDebugInfo, !hasText, !sections.isEmpty, kind != .object {
            // Only debug sections left (objcopy --only-keep-debug).
            kind = .debugSymbols
        }

        return BinaryInfo(
            path: path,
            format: .elf,
            kind: kind,
            architecture: arch,
            slices: [arch],
            uuid: buildID(file, sections: sections, littleEndian: littleEndian),
            isPIE: type == etDyn,
            hasSymbolTable: names.contains(".symtab"),
            hasEmbeddedDWARF: hasDebugInfo,
            debugLink: debugLink(file, sections: sections, binaryPath: path, fileManager: fm),
            language: language(file, sections: sections)
        )
    }

    /// Most string-table bytes read to tell the language.
    static let maxStringTableBytes: UInt64 = 64 << 20

    /// The language, from Go's own sections or else the symbol names (`.symtab`'s, or the
    /// dynamic ones a stripped binary keeps).
    static func language(_ file: FileReader, sections: [Section]) -> ProgramLanguage? {
        if sections.contains(where: { $0.name == ".gopclntab" || $0.name == ".go.buildinfo" }) { return .go }
        for name in [".strtab", ".dynstr"] {
            guard let table = sections.first(where: { $0.name == name && $0.type != shtNobits }),
                  table.size > 0, table.size <= maxStringTableBytes,
                  let data = file.bytes(at: table.offset, count: Int(table.size)),
                  let language = ProgramLanguage.detect(stringTable: data) else { continue }
            return language
        }
        return nil
    }

    static func sectionHeaders(_ file: FileReader, header h: ByteView, is64: Bool, littleEndian: Bool) -> [Section] {
        let shoff = is64 ? h.u64(40) : h.u32(32).map(UInt64.init)
        let entSize = h.u16(is64 ? 58 : 46).map(Int.init) ?? 0
        let count = h.u16(is64 ? 60 : 48).map(Int.init) ?? 0
        let strIndex = h.u16(is64 ? 62 : 50).map(Int.init) ?? 0
        guard let shoff, shoff > 0, count > 0, count < 0xFF00, entSize >= (is64 ? 64 : 40), strIndex < count,
              let table = file.bytes(at: shoff, count: count * entSize) else { return [] }
        let t = ByteView(table, littleEndian: littleEndian)
        struct Raw { let nameOffset: UInt32; let type: UInt32; let offset: UInt64; let size: UInt64 }
        var raws: [Raw] = []
        for i in 0..<count {
            let at = i * entSize
            guard let name = t.u32(at), let type = t.u32(at + 4) else { return [] }
            let offset = is64 ? t.u64(at + 24) : t.u32(at + 16).map(UInt64.init)
            let size = is64 ? t.u64(at + 32) : t.u32(at + 20).map(UInt64.init)
            guard let offset, let size else { return [] }
            raws.append(Raw(nameOffset: name, type: type, offset: offset, size: size))
        }
        let strtab = raws[strIndex]
        guard strtab.size > 0, strtab.size < 4 << 20,
              let strings = file.bytes(at: strtab.offset, count: Int(strtab.size)) else { return [] }
        let s = ByteView(strings, littleEndian: littleEndian)
        return raws.map { Section(name: s.cString(Int($0.nameOffset), max: 256) ?? "", type: $0.type, offset: $0.offset, size: $0.size) }
    }

    /// The GNU build-id note, as uppercase hex.
    static func buildID(_ file: FileReader, sections: [Section], littleEndian: Bool) -> String? {
        guard let note = sections.first(where: { $0.name == ".note.gnu.build-id" }), note.size >= 16, note.size < 4096,
              let data = file.bytes(at: note.offset, count: Int(note.size)) else { return nil }
        let n = ByteView(data, littleEndian: littleEndian)
        guard let nameSize = n.u32(0), let descSize = n.u32(4), descSize > 0, descSize <= 64 else { return nil }
        let descAt = 12 + Int((nameSize + 3) & ~3)
        return n.slice(descAt, Int(descSize)).map { $0.map { String(format: "%02X", $0) }.joined() }
    }

    /// The `.gnu_debuglink` file name, and where it was found (GDB's search order, minus the
    /// global debug directory on another host).
    static func debugLink(_ file: FileReader, sections: [Section], binaryPath: String, fileManager fm: FileManager) -> DebugLinkStatus? {
        guard let link = sections.first(where: { $0.name == ".gnu_debuglink" }), link.size > 4, link.size < 4096,
              let data = file.bytes(at: link.offset, count: Int(link.size)),
              let name = ByteView(data, littleEndian: true).cString(0, max: Int(link.size)), !name.isEmpty else { return nil }
        let dir = (binaryPath as NSString).deletingLastPathComponent
        let candidates = [
            (dir as NSString).appendingPathComponent(name),
            (dir as NSString).appendingPathComponent(".debug/\(name)"),
            "/usr/lib/debug\(dir)/\(name)",
        ]
        let found = candidates.first { $0 != binaryPath && fm.fileExists(atPath: $0) }
        return DebugLinkStatus(name: name, foundPath: found)
    }
}

// MARK: - Byte access

/// Reads byte ranges of a file at offsets.
final class FileReader {
    private let handle: FileHandle
    let size: UInt64

    init?(path: String) {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue,
              let handle = FileHandle(forReadingAtPath: path) else { return nil }
        self.handle = handle
        self.size = (try? handle.seekToEnd()) ?? 0
    }

    deinit { try? handle.close() }

    /// Exactly `count` bytes at `offset`, or nil when the range runs past the end.
    func bytes(at offset: UInt64, count: Int) -> Data? {
        guard count >= 0, offset <= size, UInt64(count) <= size - offset else { return nil }
        do {
            try handle.seek(toOffset: offset)
            let data = try handle.read(upToCount: count) ?? Data()
            return data.count == count ? data : nil
        } catch {
            return nil
        }
    }
}

/// Bounds-checked integer and string reads from a byte buffer.
struct ByteView {
    let data: Data
    let littleEndian: Bool

    init(_ data: Data, littleEndian: Bool) {
        self.data = data
        self.littleEndian = littleEndian
    }

    func slice(_ offset: Int, _ count: Int) -> Data? {
        guard offset >= 0, count >= 0, offset + count <= data.count else { return nil }
        let start = data.startIndex + offset
        return data.subdata(in: start..<(start + count))
    }

    private func integer<T: FixedWidthInteger>(_ offset: Int, _: T.Type) -> T? {
        let width = MemoryLayout<T>.size
        guard offset >= 0, offset + width <= data.count else { return nil }
        var value: T = 0
        let start = data.startIndex + offset
        for i in 0..<width {
            let byte = T(data[start + i])
            value |= littleEndian ? byte << (8 * i) : byte << (8 * (width - 1 - i))
        }
        return value
    }

    func u8(_ offset: Int) -> UInt8? { integer(offset, UInt8.self) }
    func u16(_ offset: Int) -> UInt16? { integer(offset, UInt16.self) }
    func u32(_ offset: Int) -> UInt32? { integer(offset, UInt32.self) }
    func u64(_ offset: Int) -> UInt64? { integer(offset, UInt64.self) }

    /// The NUL-terminated string at `offset`, reading at most `max` bytes.
    func cString(_ offset: Int, max: Int) -> String? {
        guard offset >= 0, offset < data.count else { return nil }
        let start = data.startIndex + offset
        let end = Swift.min(data.endIndex, start + max)
        let bytes = data[start..<end]
        let stop = bytes.firstIndex(of: 0) ?? end
        return String(decoding: data[start..<stop], as: UTF8.self)
    }
}
