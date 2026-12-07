import XCTest
import Foundation
@testable import DebuggerCore

/// Builds a minimal 64-bit little-endian ELF: header, section contents, `.shstrtab`, section table.
private struct ELFBuilder {
    struct Section {
        let name: String
        var type: UInt32 = 1          // SHT_PROGBITS
        var data: Data = Data([0])
    }

    var type: UInt16 = 2              // ET_EXEC
    var machine: UInt16 = 183         // EM_AARCH64
    var sections: [Section] = []

    func build() -> Data {
        var names = Data([0])
        var nameOffsets: [UInt32] = []
        for section in sections + [Section(name: ".shstrtab", type: 3)] {
            nameOffsets.append(UInt32(names.count))
            names.append(contentsOf: Array(section.name.utf8) + [0])
        }
        var body = Data(count: 64)
        var placed: [(offset: UInt64, size: UInt64)] = []
        for section in sections {
            placed.append((UInt64(body.count), UInt64(section.data.count)))
            body.append(section.data)
        }
        placed.append((UInt64(body.count), UInt64(names.count)))
        body.append(names)
        while body.count % 8 != 0 { body.append(0) }
        let shoff = UInt64(body.count)

        // Section 0 is the null section.
        var table = Data(count: 64)
        for (index, section) in (sections + [Section(name: ".shstrtab", type: 3)]).enumerated() {
            var entry = Data(count: 64)
            entry.put(nameOffsets[index], at: 0)
            entry.put(section.type, at: 4)
            entry.put(placed[index].offset, at: 24)
            entry.put(placed[index].size, at: 32)
            table.append(entry)
        }
        body.append(table)

        let count = UInt16(sections.count + 2)
        body.replaceSubrange(0..<4, with: [0x7F, 0x45, 0x4C, 0x46])
        body[4] = 2      // ELFCLASS64
        body[5] = 1      // ELFDATA2LSB
        body[6] = 1      // EV_CURRENT
        body.put(type, at: 16)
        body.put(machine, at: 18)
        body.put(shoff, at: 40)
        body.put(UInt16(64), at: 58)
        body.put(count, at: 60)
        body.put(count - 1, at: 62)
        return body
    }
}

private extension Data {
    mutating func put<T: FixedWidthInteger>(_ value: T, at offset: Int) {
        Swift.withUnsafeBytes(of: value.littleEndian) { replaceSubrange(offset..<(offset + MemoryLayout<T>.size), with: $0) }
    }
}

final class BinaryInspectorTests: XCTestCase {
    private var root: URL!
    private let fm = FileManager.default

    override func setUp() {
        root = fm.temporaryDirectory.appendingPathComponent("archer-inspect-\(UUID().uuidString)")
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? fm.removeItem(at: root)
    }

    private func write(_ name: String, _ data: Data) -> String {
        let url = root.appendingPathComponent(name)
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        fm.createFile(atPath: url.path, contents: data)
        return url.path
    }

    // MARK: ELF

    func testELFExecutableWithDebugInfo() throws {
        let path = write("kernel.elf", ELFBuilder(type: 3, machine: 183, sections: [
            .init(name: ".interp"), .init(name: ".text"), .init(name: ".symtab", type: 2), .init(name: ".debug_info"),
        ]).build())
        let info = try XCTUnwrap(BinaryInspector.inspect(path: path))
        XCTAssertEqual(info.format, .elf)
        XCTAssertEqual(info.kind, .executable)
        XCTAssertEqual(info.architecture, .aarch64)
        XCTAssertTrue(info.isPIE)
        XCTAssertTrue(info.hasSymbolTable)
        XCTAssertEqual(info.debugInfo, .embeddedDWARF)
        XCTAssertEqual(info.summary, "ELF arm64 executable")
    }

    func testStrippedELF() throws {
        let path = write("stripped", ELFBuilder(type: 2, machine: 62, sections: [.init(name: ".text")]).build())
        let info = try XCTUnwrap(BinaryInspector.inspect(path: path))
        XCTAssertEqual(info.architecture, .x86_64)
        XCTAssertFalse(info.isPIE)
        XCTAssertFalse(info.hasSymbolTable)
        XCTAssertEqual(info.debugInfo, .none)
    }

    func testELFKinds() throws {
        let library = write("lib.so", ELFBuilder(type: 3, sections: [.init(name: ".text"), .init(name: ".dynamic")]).build())
        XCTAssertEqual(try XCTUnwrap(BinaryInspector.inspect(path: library)).kind, .library)
        let debugOnly = write("app.debug", ELFBuilder(type: 2, sections: [
            .init(name: ".text", type: 8), .init(name: ".debug_info"),
        ]).build())
        XCTAssertEqual(try XCTUnwrap(BinaryInspector.inspect(path: debugOnly)).kind, .debugSymbols)
        let object = write("a.o", ELFBuilder(type: 1, machine: 40, sections: [.init(name: ".text")]).build())
        let info = try XCTUnwrap(BinaryInspector.inspect(path: object))
        XCTAssertEqual(info.kind, .object)
        XCTAssertEqual(info.architecture, .arm32)
    }

    func testELFBuildIDNote() throws {
        var note = Data()
        note.append(contentsOf: [4, 0, 0, 0, 4, 0, 0, 0, 3, 0, 0, 0])   // namesz, descsz, NT_GNU_BUILD_ID
        note.append(contentsOf: Array("GNU".utf8) + [0])
        note.append(contentsOf: [0xDE, 0xAD, 0xBE, 0xEF])
        let path = write("id", ELFBuilder(sections: [.init(name: ".text"), .init(name: ".note.gnu.build-id", type: 7, data: note)]).build())
        XCTAssertEqual(try XCTUnwrap(BinaryInspector.inspect(path: path)).uuid, "DEADBEEF")
    }

    func testELFDebugLinkFoundBesideOrInDebugFolder() throws {
        let link = Data(Array("app.debug".utf8) + [0, 0, 0, 0xAA, 0xBB, 0xCC, 0xDD])
        let path = write("bin/app", ELFBuilder(sections: [.init(name: ".text"), .init(name: ".gnu_debuglink", data: link)]).build())

        var info = try XCTUnwrap(BinaryInspector.inspect(path: path))
        XCTAssertEqual(info.debugLink, DebugLinkStatus(name: "app.debug", foundPath: nil))
        XCTAssertEqual(info.debugInfo, .none)

        let found = write("bin/.debug/app.debug", Data([0]))
        info = try XCTUnwrap(BinaryInspector.inspect(path: path))
        XCTAssertEqual(info.debugLink?.foundPath, found)
        XCTAssertEqual(info.debugInfo, .debugLink(path: found))
    }

    func testArchitectureDerivationReadsTheELFHeader() {
        let path = write("x86.elf", ELFBuilder(machine: 62, sections: [.init(name: ".text")]).build())
        XCTAssertEqual(ConnectionDerivation.architecture(into: "architecture").value(forPath: path),
                       TargetArchitecture.x86_64.rawValue)
        // Always replaces the picker's value, which is never empty.
        let config = ConnectionDerivation.apply([.architecture(into: TargetConnectionConfig.CommonKey.architecture)],
                                                path: path, to: TargetConnectionConfig(architecture: .aarch64), overwrite: false)
        XCTAssertEqual(config.architecture, .x86_64)
    }

    // MARK: Unreadable

    func testUnknownAndMissingFiles() throws {
        XCTAssertNil(BinaryInspector.inspect(path: root.appendingPathComponent("nope").path))
        XCTAssertNil(BinaryInspector.inspect(path: root.path), "a folder isn't a binary")
        XCTAssertNil(BinaryInspector.inspect(path: "  "))
        let text = write("notes.txt", Data("hello world".utf8))
        XCTAssertEqual(try XCTUnwrap(BinaryInspector.inspect(path: text)).format, .unknown)
        let tiny = write("tiny", Data([0x7F]))
        XCTAssertEqual(try XCTUnwrap(BinaryInspector.inspect(path: tiny)).format, .unknown)
        let truncated = write("trunc.elf", Data([0x7F, 0x45, 0x4C, 0x46, 2, 1, 1, 0]))
        XCTAssertEqual(try XCTUnwrap(BinaryInspector.inspect(path: truncated)).format, .elf)
    }

    // MARK: Mach-O (built with the local toolchain)

    /// Runs a tool; false when it isn't installed or fails.
    @discardableResult
    private func run(_ tool: String, _ args: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        process.arguments = [tool] + args
        process.currentDirectoryURL = root
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    /// Compiles `name.c` to `name.o` (with `-g` when asked) and links it to `name`.
    private func build(_ name: String, debug: Bool, source: String = "int f(int x){return x+1;}\nint main(void){return f(1);}\n",
                       arch: [String] = []) -> String? {
        _ = write("\(name).c", Data(source.utf8))
        let archFlags = arch.flatMap { ["-arch", $0] }
        guard run("clang", archFlags + (debug ? ["-g"] : []) + ["-c", "\(name).c", "-o", "\(name).o"]),
              run("clang", archFlags + ["\(name).o", "-o", name]) else { return nil }
        return root.appendingPathComponent(name).path
    }

    func testMachODebugMapDSYMAndStripping() throws {
        guard let exe = build("hello", debug: true) else { return print("  (clang unavailable: skipped)") }
        var info = try XCTUnwrap(BinaryInspector.inspect(path: exe))
        XCTAssertEqual(info.format, .machO)
        XCTAssertEqual(info.kind, .executable)
        XCTAssertEqual(info.architecture, .host)
        XCTAssertNotNil(info.uuid)
        XCTAssertEqual(info.debugMap, DebugMapStatus(objectFiles: 1, missing: 0, firstMissing: nil))
        XCTAssertEqual(info.debugInfo, .debugMap(objectFiles: 1, missing: 0))

        // A matching dSYM wins over the debug map.
        XCTAssertTrue(run("dsymutil", ["hello"]))
        info = try XCTUnwrap(BinaryInspector.inspect(path: exe))
        XCTAssertEqual(info.dsym?.uuidMatches, true)
        XCTAssertEqual(info.debugInfo, .dsym(path: exe + ".dSYM"))

        // The DWARF file inside the dSYM is debug symbols with embedded DWARF.
        let dwarf = root.appendingPathComponent("hello.dSYM/Contents/Resources/DWARF/hello").path
        let dsymInfo = try XCTUnwrap(BinaryInspector.inspect(path: dwarf))
        XCTAssertEqual(dsymInfo.kind, .debugSymbols)
        XCTAssertTrue(dsymInfo.hasEmbeddedDWARF)
        XCTAssertEqual(dsymInfo.uuid, info.uuid)

        // Object files gone and no dSYM: nothing left.
        try fm.removeItem(atPath: exe + ".dSYM")
        try fm.removeItem(atPath: exe + ".o")
        info = try XCTUnwrap(BinaryInspector.inspect(path: exe))
        XCTAssertEqual(info.debugMap?.missing, 1)
        XCTAssertEqual(info.debugInfo, .none)
        XCTAssertTrue(info.hasSymbolTable)

        XCTAssertTrue(run("strip", ["hello"]))
        info = try XCTUnwrap(BinaryInspector.inspect(path: exe))
        XCTAssertFalse(info.hasSymbolTable)
        XCTAssertNil(info.debugMap)
    }

    func testStaleDSYMIsReportedAndIgnored() throws {
        guard let exe = build("app", debug: true),
              build("other", debug: true, source: "int main(void){return 7;}\n") != nil,
              run("dsymutil", ["other", "-o", "app.dSYM"]) else { return print("  (clang unavailable: skipped)") }
        let info = try XCTUnwrap(BinaryInspector.inspect(path: exe))
        XCTAssertEqual(info.dsym?.uuidMatches, false)
        XCTAssertEqual(info.debugInfo, .debugMap(objectFiles: 1, missing: 0), "falls back to the debug map")

        // An explicit dSYM path is checked the same way.
        let explicit = try XCTUnwrap(BinaryInspector.inspect(path: exe, dsymPath: root.appendingPathComponent("app.dSYM").path))
        XCTAssertEqual(explicit.dsym?.uuidMatches, false)
    }

    func testUniversalBinaryPicksTheRequestedSlice() throws {
        guard let exe = build("fat", debug: false, arch: ["arm64", "x86_64"]) else { return print("  (clang unavailable: skipped)") }
        let host = try XCTUnwrap(BinaryInspector.inspect(path: exe))
        XCTAssertEqual(host.format, .machOUniversal)
        XCTAssertEqual(Set(host.slices), [.aarch64, .x86_64])
        XCTAssertEqual(host.architecture, .host)
        let other: TargetArchitecture = TargetArchitecture.host == .aarch64 ? .x86_64 : .aarch64
        let picked = try XCTUnwrap(BinaryInspector.inspect(path: exe, preferring: other))
        XCTAssertEqual(picked.architecture, other)
        XCTAssertNotEqual(picked.uuid, host.uuid, "each slice has its own UUID")
        XCTAssertEqual(BinaryInspector.machOUUIDs(atPath: exe).count, 2)
    }
}

final class TargetAssessmentTests: XCTestCase {
    private func descriptor(_ id: String, _ formats: Set<BinaryFormat>?, note: TargetNote? = nil) -> BackendDescriptor {
        BackendDescriptor(
            id: id, displayName: id.uppercased(), subtitle: "", capabilities: [],
            targetFiles: formats.map { TargetFileSupport(formats: $0, programFieldKey: "program", emptyProgramNote: note) },
            factory: { fatalError("unused") })
    }

    private lazy var lldb = descriptor("lldb", [.machO])
    private lazy var gdb = descriptor("gdb", [.elf], note: TargetNote(.info, "No symbol file."))
    private lazy var mock = descriptor("mock", nil)
    private var all: [BackendDescriptor] { [mock, lldb, gdb] }
    private let request = TargetInspectionRequest(path: "/bin/app")

    private func assess(_ info: BinaryInfo?, backend: BackendDescriptor? = nil, host: TargetArchitecture = .aarch64,
                        request: TargetInspectionRequest? = nil) -> TargetAssessment? {
        TargetAssessment.make(info: info, request: request ?? self.request, backend: backend ?? lldb, all: all, host: host)
    }

    private func feature(_ a: TargetAssessment, _ kind: TargetFeature.Kind) -> Bool? {
        a.features.first { $0.kind == kind }?.isAvailable
    }

    func testSourceLevelTarget() throws {
        let info = BinaryInfo(path: "/bin/app", format: .machO, kind: .executable, architecture: .aarch64,
                              slices: [.aarch64], hasSymbolTable: true, dsym: DSYMMatch(path: "/bin/app.dSYM", uuidMatches: true))
        let a = try XCTUnwrap(assess(info))
        XCTAssertEqual(a.summary, "Mach-O arm64 executable · debug info from dSYM")
        XCTAssertEqual(a.hasSource, true)
        XCTAssertEqual(feature(a, .source), true)
        XCTAssertEqual(feature(a, .variables), true)
        XCTAssertEqual(a.notes, [])
        XCTAssertNil(a.suggestedBackendID)
    }

    func testSymbolsOnlyAndStripped() throws {
        let symbols = BinaryInfo(path: "/bin/app", format: .machO, kind: .executable, architecture: .aarch64, hasSymbolTable: true)
        let a = try XCTUnwrap(assess(symbols))
        XCTAssertEqual(a.hasSource, false)
        XCTAssertEqual(feature(a, .functionNames), true)
        XCTAssertEqual(feature(a, .source), false)
        XCTAssertEqual(feature(a, .machineLevel), true)
        XCTAssertEqual(a.notes.map(\.severity), [.info])
        XCTAssertEqual(a.notes.first?.fix, "Build with -g for source-level debugging.")

        let stripped = BinaryInfo(path: "/bin/app", format: .machO, kind: .executable, architecture: .aarch64)
        let s = try XCTUnwrap(assess(stripped))
        XCTAssertTrue(s.summary.hasSuffix("· stripped"))
        XCTAssertEqual(feature(s, .functionNames), false)
        XCTAssertEqual(s.notes.map(\.severity), [.warning])
    }

    func testStaleDSYMAndMissingObjectFiles() throws {
        let stale = BinaryInfo(path: "/bin/app", format: .machO, kind: .executable, architecture: .aarch64, hasSymbolTable: true,
                               dsym: DSYMMatch(path: "/bin/app.dSYM", uuidMatches: false),
                               debugMap: DebugMapStatus(objectFiles: 3, missing: 3, firstMissing: "/build/a.o"))
        let a = try XCTUnwrap(assess(stale))
        XCTAssertEqual(a.hasSource, false)
        XCTAssertEqual(a.notes.count, 2, "stale dSYM, then the gone object files; no generic 'build with -g'")
        XCTAssertTrue(a.notes[0].message.contains("another build"))
        XCTAssertEqual(a.notes[0].fix, "Regenerate it: dsymutil app")
        XCTAssertTrue(a.notes[1].message.contains("a.o"))

        let partial = BinaryInfo(path: "/bin/app", format: .machO, kind: .executable, hasSymbolTable: true,
                                 debugMap: DebugMapStatus(objectFiles: 4, missing: 1, firstMissing: "/b.o"))
        let p = try XCTUnwrap(assess(partial))
        XCTAssertEqual(p.hasSource, true)
        XCTAssertEqual(p.notes.map(\.severity), [.info])
        XCTAssertTrue(p.summary.hasSuffix("debug info from 3 of 4 object files"))
    }

    func testWrongFormatSuggestsAnotherBackend() throws {
        let elf = BinaryInfo(path: "/bin/app", format: .elf, kind: .executable, architecture: .x86_64, hasSymbolTable: true,
                             hasEmbeddedDWARF: true)
        let a = try XCTUnwrap(assess(elf, backend: lldb))
        XCTAssertEqual(a.suggestedBackendID, "gdb")
        XCTAssertEqual(a.notes.first?.severity, .warning)
        XCTAssertEqual(a.notes.first?.fix, "Use GDB for this file.")
        XCTAssertEqual(a.features, [], "no promises for a file this backend can't open")
        XCTAssertNil(a.hasSource)
        XCTAssertNil(try XCTUnwrap(assess(elf, backend: gdb)).suggestedBackendID)
    }

    func testUniversalAndRosettaNotes() throws {
        let fat = BinaryInfo(path: "/bin/app", format: .machOUniversal, kind: .executable, architecture: .x86_64,
                             slices: [.x86_64, .aarch64], hasSymbolTable: true, hasEmbeddedDWARF: true)
        let a = try XCTUnwrap(assess(fat, host: .aarch64))
        XCTAssertEqual(a.slices, [.x86_64, .aarch64])
        XCTAssertEqual(a.selectedSlice, .x86_64)
        XCTAssertTrue(a.notes.contains { $0.message.contains("Universal binary") })
        XCTAssertTrue(a.notes.contains { $0.message.contains("Rosetta") })
        XCTAssertFalse(try XCTUnwrap(assess(fat, host: .x86_64)).notes.contains { $0.message.contains("Rosetta") })
    }

    func testKindsWarn() throws {
        let object = BinaryInfo(path: "/a.o", format: .machO, kind: .object, hasSymbolTable: true, hasEmbeddedDWARF: true)
        XCTAssertEqual(try XCTUnwrap(assess(object)).notes.first?.severity, .warning)
        let dsym = BinaryInfo(path: "/x", format: .machO, kind: .debugSymbols, hasSymbolTable: true, hasEmbeddedDWARF: true)
        XCTAssertTrue(try XCTUnwrap(assess(dsym)).notes.first?.message.contains("only debug symbols") == true)
    }

    func testNoFileUnreadableAndNoSupport() throws {
        let empty = TargetInspectionRequest(path: "")
        XCTAssertNil(assess(nil, backend: lldb, request: empty), "LLDB says nothing until a file is picked")
        let gdbEmpty = try XCTUnwrap(assess(nil, backend: gdb, request: empty))
        XCTAssertEqual(gdbEmpty.hasSource, false)
        XCTAssertEqual(gdbEmpty.notes.map(\.message), ["No symbol file."])

        let missing = try XCTUnwrap(assess(nil))
        XCTAssertNil(missing.hasSource, "unknown: the perspective stays the usual one")
        XCTAssertEqual(missing.summary, "File not found")

        let text = try XCTUnwrap(assess(BinaryInfo(path: "/x.txt", format: .unknown)))
        XCTAssertNil(text.hasSource)
        XCTAssertNil(assess(nil, backend: mock))
    }

    func testRequestReadsTheConfiguredKeys() {
        let support = TargetFileSupport(formats: [.machO], programFieldKey: "exe", debugSymbolsFieldKey: "dsym",
                                        architectureSliceKey: "slice")
        let config = TargetConnectionConfig(settings: ["exe": .string(" /bin/app "), "dsym": .string("/bin/app.dSYM"),
                                                       "slice": .string(TargetArchitecture.x86_64.rawValue)])
        XCTAssertEqual(support.request(for: config),
                       TargetInspectionRequest(path: "/bin/app", dsymPath: "/bin/app.dSYM", preferredSlice: .x86_64))
        XCTAssertTrue(support.accepts(.machOUniversal))
        XCTAssertFalse(support.accepts(.elf))
    }

    // MARK: - Program language

    private func table(_ names: String...) -> Data {
        Data(("\0" + names.joined(separator: "\0") + "\0").utf8)
    }

    func testDetectsLanguageFromSymbolNames() {
        XCTAssertEqual(ProgramLanguage.detect(stringTable: table("_main", "__RNvCsl28HU4nYgSl_4sort4main",
                                                                 "__RNvNtCs_3std2rt10lang_start", "_rust_begin_unwind")), .rust)
        XCTAssertEqual(ProgramLanguage.detect(stringTable: table("_ZN3std2rt10lang_start17h0123456789abcdefE", "__Z3foov")), .rust)
        XCTAssertEqual(ProgramLanguage.detect(stringTable: table("main.main", "runtime.main", "runtime.goexit")), .go)
        XCTAssertEqual(ProgramLanguage.detect(stringTable: table("_main", "_$s4main3AppV", "_swift_retain", "_objc_msgSend")), .swift)
        XCTAssertEqual(ProgramLanguage.detect(stringTable: table("_main", "_objc_msgSend", "_OBJC_CLASS_$_NSString")), .objectiveC)
        XCTAssertEqual(ProgramLanguage.detect(stringTable: table("_main", "__ZNSt3__112basic_stringIcEC1Ev")), .cpp)
        XCTAssertEqual(ProgramLanguage.detect(stringTable: table("main", "_ZNSt6vectorIiE9push_backEv")), .cpp)
        XCTAssertEqual(ProgramLanguage.detect(stringTable: table("_main", "_printf")), .c)
        XCTAssertNil(ProgramLanguage.detect(stringTable: Data([0, 0])))
    }

    func testRustAndGoRunPastTheirRuntimeToTheProgramsMain() {
        XCTAssertEqual(ProgramLanguage.rust.entryFunctions, ["/^[A-Za-z_][A-Za-z0-9_]*::main$/", "main"])
        XCTAssertEqual(ProgramLanguage.go.entryFunctions, ["main.main", "main"])
        XCTAssertEqual(ProgramLanguage.swift.entryFunctions, ["main"])
    }

    func testSummaryNamesTheLanguage() throws {
        let info = BinaryInfo(path: "/bin/app", format: .machO, kind: .executable, architecture: .aarch64,
                              slices: [.aarch64], hasSymbolTable: true, hasEmbeddedDWARF: true, language: .rust)
        XCTAssertEqual(try XCTUnwrap(assess(info)).summary, "Mach-O arm64 executable · Rust · debug info embedded")
    }
}
