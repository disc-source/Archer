import XCTest
import DebuggerCore
@testable import DebuggerUI

final class ValueInspectorPresentationTests: XCTestCase {
    private func make(
        bytes: Data = Data(), label: String = "", pc: Address? = nil, token: String? = nil,
        arch: TargetArchitecture = .x86_64
    ) -> ValueInspectorFooterModel {
        .make(selectedBytes: bytes, selectedLabel: label, activePC: pc, highlightedToken: token, architecture: arch)
    }

    func testSelectedValueReadout() {
        // -2 as little-endian u64; the PC must be ignored while a value is selected.
        let model = make(bytes: Data([0xfe, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff]), label: "rax", pc: Address(0x1000))
        guard case .value(let r) = model.status else { return XCTFail("expected .value, got \(model.status)") }
        XCTAssertEqual(r.label, "rax")
        XCTAssertEqual(r.hexText, "hex: \(Address(0xffff_ffff_ffff_fffe).shortHex)")
        XCTAssertEqual(r.unsignedText, "u64: 18446744073709551614")
        XCTAssertEqual(r.signedText, "i64: -2")
        XCTAssertEqual(r.binaryText, "bin: 1111111111111110")
    }

    func testProgramCounterWhenNothingSelected() {
        let pc = Address(0x4000)
        XCTAssertEqual(make(pc: pc, arch: .aarch64).status,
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

    func testReadUInt64LE() {
        XCTAssertEqual(ValueInspectorFooterModel.readUInt64LE(Data([0x01, 0x02])), 0x0201)
        XCTAssertEqual(ValueInspectorFooterModel.readUInt64LE(Data([1, 0, 0, 0, 0, 0, 0, 0, 0xff])), 1)  // only first 8 bytes
        XCTAssertEqual(ValueInspectorFooterModel.readUInt64LE(Data([0xff, 0x34, 0x12]).dropFirst()), 0x1234)  // sliced data
    }
}
