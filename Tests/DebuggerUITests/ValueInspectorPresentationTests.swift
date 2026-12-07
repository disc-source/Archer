import XCTest
import DebuggerCore
@testable import DebuggerUI

final class ValueInspectorPresentationTests: XCTestCase {
    private func make(
        inspected: InspectedValue? = nil, snapshot: Data = Data(), width: ValueWidth? = nil,
        registers: [RegisterValue] = [], hexChunk: MemoryChunk? = nil, stackChunk: MemoryChunk? = nil,
        sources: ValueInspectorSources = .all, pc: Address? = nil, token: String? = nil,
        arch: TargetArchitecture = .x86_64
    ) -> ValueInspectorFooterModel {
        .make(inspected: inspected, snapshot: snapshot, width: width, registers: registers,
              hexChunk: hexChunk, stackChunk: stackChunk, sources: sources,
              activePC: pc, highlightedToken: token, architecture: arch)
    }

    private func readout(_ model: ValueInspectorFooterModel, file: StaticString = #filePath, line: UInt = #line) -> ValueReadout? {
        guard case .value(let r) = model.status else {
            XCTFail("expected .value, got \(model.status)", file: file, line: line)
            return nil
        }
        return r
    }

    func testSelectedValueReadout() {
        // -2 as little-endian u64; the PC must be ignored while a value is selected.
        let model = make(inspected: .register("rax"), snapshot: Data([0xfe, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff]),
                         sources: ValueInspectorSources(registers: false, hex: false, stack: false), pc: Address(0x1000))
        guard let r = readout(model) else { return }
        XCTAssertEqual(r.label, "rax")
        XCTAssertEqual(r.width, .bits64)
        XCTAssertEqual(r.hexText, "hex: 0xfffffffffffffffe")
        XCTAssertEqual(r.unsignedText, "u64: 18446744073709551614")
        XCTAssertEqual(r.signedText, "i64: -2")
        XCTAssertEqual(r.floatText, "f64: nan")
        XCTAssertEqual(r.binaryText, "bin: " + Array(repeating: "11111111", count: 7).joined(separator: " ") + " 11111110")
        XCTAssertTrue(r.isStale, "registers are not kept current, so this is the selection-time value")
    }

    func testRegisterIsReadFromTheCurrentValues() {
        let model = make(inspected: .register("rax"), snapshot: Data([1, 0, 0, 0, 0, 0, 0, 0]),
                         registers: [RegisterValue(number: 0, name: "rax", rawHex: "0x2a")])
        guard let r = readout(model) else { return }
        XCTAssertEqual(r.unsignedText, "u64: 42")
        XCTAssertFalse(r.isStale)
    }

    func testMemoryIsReadFromTheLoadedChunks() {
        let hex = MemoryChunk(address: Address(0x1000), bytes: Data(0..<16))
        let stack = MemoryChunk(address: Address(0x8000), bytes: Data([0x78, 0x56, 0x34, 0x12]))
        let fromHex = make(inspected: .memory(Address(0x1002), .virtual), snapshot: Data(repeating: 0, count: 8), hexChunk: hex)
        XCTAssertEqual(readout(fromHex)?.hexText, "hex: 0x0908070605040302")

        // Only 4 bytes loaded: the 64-bit default falls back to 32-bit, and 64-bit is not offered.
        let fromStack = make(inspected: .memory(Address(0x8000), .virtual), snapshot: Data(), hexChunk: hex, stackChunk: stack)
        guard let r = readout(fromStack) else { return }
        XCTAssertEqual(r.width, .bits32)
        XCTAssertEqual(r.availableWidths, [.bits8, .bits16, .bits32])
        XCTAssertEqual(r.hexText, "hex: 0x12345678")
        XCTAssertFalse(r.isStale)

        // Another memory space, or the hex panel hidden: the selection-time bytes, marked stale.
        let physical = make(inspected: .memory(Address(0x1002), .physical), snapshot: Data([7]), hexChunk: hex)
        XCTAssertEqual(readout(physical)?.isStale, true)
        let hidden = make(inspected: .memory(Address(0x1002), .virtual), snapshot: Data([7]), hexChunk: hex,
                          sources: ValueInspectorSources(registers: true, hex: false, stack: true))
        XCTAssertEqual(readout(hidden)?.unsignedText, "u8: 7")
    }

    func testMemoryStopsAtTheFirstUnreadableByte() {
        let chunk = MemoryChunk(address: Address(0x1000), bytes: Data(repeating: 0xaa, count: 8), unreadableOffsets: [3])
        XCTAssertEqual(ValueInspectorFooterModel.liveBytes(of: .memory(Address(0x1000), .virtual), registers: [],
                                                           hexChunk: chunk, stackChunk: nil, sources: .all),
                       Data([0xaa, 0xaa, 0xaa]))
    }

    func testWidths() {
        let bytes = Data([0x00, 0x00, 0x80, 0xbf, 0xff, 0xff, 0xff, 0xff])
        let sources = ValueInspectorSources(registers: false, hex: false, stack: false)
        func at(_ width: ValueWidth?, arch: TargetArchitecture = .x86_64) -> ValueReadout? {
            readout(make(inspected: .register("r"), snapshot: bytes, width: width, sources: sources, arch: arch))
        }
        XCTAssertEqual(at(.bits32)?.floatText, "f32: -1.0")
        XCTAssertEqual(at(.bits32)?.signedText, "i32: -1082130432")
        XCTAssertEqual(at(.bits16)?.hexText, "hex: 0x0000")
        XCTAssertNil(at(.bits16)?.floatText)
        XCTAssertEqual(at(.bits8)?.binaryText, "bin: 00000000")
        XCTAssertEqual(at(nil, arch: .x86_32)?.width, .bits32, "defaults to the pointer width")
        XCTAssertEqual(at(nil)?.width, .bits64)
    }

    func testProgramCounterWhenNothingSelected() {
        let pc = Address(0x4000)
        XCTAssertEqual(make(pc: pc, arch: .aarch64).status,
                       .programCounter("PC: \(pc.formattedHex(width: TargetArchitecture.aarch64.hexAddressWidth))"))
        // A selection with no bytes at all also falls back to the PC.
        XCTAssertEqual(make(inspected: .register("rax"), pc: pc, arch: .aarch64).status,
                       .programCounter("PC: \(pc.formattedHex(width: TargetArchitecture.aarch64.hexAddressWidth))"))
    }

    func testIdleWhenNothingSelectedAndNoPC() {
        XCTAssertEqual(make().status, .idle)
    }

    func testHighlightAndArchitecture() {
        XCTAssertEqual(make(token: "rsp").highlightText, "Highlight: rsp ✕")
        XCTAssertNil(make().highlightText)
        XCTAssertEqual(make(arch: .aarch64).architectureName, TargetArchitecture.aarch64.displayName)
    }

    @MainActor
    func testFooterActionsRouteThroughStore() {
        let store = DebugStore(registry: BackendRegistry(), defaults: UserDefaults(suiteName: "archer-tests-\(UUID().uuidString)")!)
        store.memory.inspect(.register("rax"), bytes: Data([1]))
        store.handle(ValueInspectorFooterAction.setWidth(.bits16))
        XCTAssertEqual(store.memory.inspectorWidth, .bits16)
        store.handle(ValueInspectorFooterAction.clearValue)
        XCTAssertNil(store.memory.inspected)
    }

    func testReadUInt64LE() {
        XCTAssertEqual(ValueInspectorFooterModel.readUInt64LE(Data([0x01, 0x02])), 0x0201)
        XCTAssertEqual(ValueInspectorFooterModel.readUInt64LE(Data([1, 0, 0, 0, 0, 0, 0, 0, 0xff])), 1)  // only first 8 bytes
        XCTAssertEqual(ValueInspectorFooterModel.readUInt64LE(Data([0xff, 0x34, 0x12]).dropFirst()), 0x1234)  // sliced data
    }
}
