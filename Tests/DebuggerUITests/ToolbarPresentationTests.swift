import XCTest
import DebuggerCore
@testable import DebuggerUI

final class ToolbarPresentationTests: XCTestCase {
    private func paused(_ reason: StopReason = .breakpointHit, signal: String? = nil, meaning: String? = nil) -> SessionStatus {
        .paused(StopInfo(reason: reason, signalName: signal, signalMeaning: meaning))
    }

    func testExecutionControlsPerStatus() {
        let running = ExecutionControlsModel(status: .running)
        XCTAssertTrue(running.isRunning)
        XCTAssertFalse(running.canStep)
        XCTAssertTrue(running.canStop)

        let stopped = ExecutionControlsModel(status: paused())
        XCTAssertFalse(stopped.isRunning)
        XCTAssertTrue(stopped.canContinue)
        XCTAssertTrue(stopped.canStep)
        XCTAssertFalse(stopped.continueIsRestart)

        let exited = ExecutionControlsModel(status: paused(.exited))
        XCTAssertTrue(exited.continueIsRestart)
        XCTAssertFalse(exited.canStep)
        XCTAssertFalse(exited.canStop, "an exited target has nothing to stop")

        let connecting = ExecutionControlsModel(status: .connecting)
        XCTAssertTrue(connecting.canStop)
        XCTAssertFalse(connecting.canContinue)

        let disconnected = ExecutionControlsModel(status: .disconnected)
        XCTAssertFalse(disconnected.canStop)
        XCTAssertFalse(disconnected.canContinue)
    }

    func testBadgeToneAndDetail() {
        let sig = SessionBadgeModel(status: paused(.signalReceived, signal: "SIGSEGV", meaning: "Segmentation fault"), sessionTitle: "kernel")
        XCTAssertEqual(sig.tone, .signal)
        XCTAssertEqual(sig.detail, "SIGSEGV (Segmentation fault)")
        XCTAssertEqual(sig.helpText, "kernel · SIGSEGV (Segmentation fault)")

        let sigNoMeaning = SessionBadgeModel(status: paused(.signalReceived, signal: "SIGTRAP", meaning: ""), sessionTitle: nil)
        XCTAssertEqual(sigNoMeaning.detail, "SIGTRAP")
        XCTAssertEqual(sigNoMeaning.title, "No Target")

        let bp = SessionBadgeModel(status: paused(), sessionTitle: "a.out")
        XCTAssertEqual(bp.tone, .paused)
        XCTAssertEqual(bp.detail, StopReason.breakpointHit.rawValue)

        XCTAssertEqual(SessionBadgeModel(status: .running, sessionTitle: nil).tone, .running)
        XCTAssertEqual(SessionBadgeModel(status: .error("x"), sessionTitle: nil).tone, .error)
        XCTAssertEqual(SessionBadgeModel(status: .disconnected, sessionTitle: nil).tone, .idle)
    }

    func testActivityStatePriority() {
        XCTAssertEqual(ActivityModel(txActive: false, rxActive: false, isLoading: true, loadingLabel: "Regs", showLoadedFlash: true).state, .loading("Regs"))
        XCTAssertEqual(ActivityModel(txActive: false, rxActive: false, isLoading: true, loadingLabel: nil, showLoadedFlash: false).state, .loading("Loading…"))
        XCTAssertEqual(ActivityModel(txActive: false, rxActive: false, isLoading: false, loadingLabel: nil, showLoadedFlash: true).state, .loadedFlash)
        XCTAssertEqual(ActivityModel(txActive: true, rxActive: false, isLoading: false, loadingLabel: nil, showLoadedFlash: false).state, .idle)
    }

    func testSymbolLoadDraft() {
        XCTAssertFalse(SymbolLoadDraft(path: "   ").canLoad)
        let draft = SymbolLoadDraft(path: "/k.elf", offset: "0xffffffff80000000")
        XCTAssertTrue(draft.canLoad)
        XCTAssertEqual(draft.textOffset, Address(0xffffffff80000000))
        XCTAssertNil(SymbolLoadDraft(path: "/k.elf", offset: "").textOffset)
    }

    func testToolbarMakeCapabilities() {
        let activity = ActivityModel(txActive: false, rxActive: false, isLoading: false, loadingLabel: nil, showLoadedFlash: false)
        let plain = ToolbarModel.make(status: .running, sessionTitle: nil, activity: activity, canGoBack: true, canGoForward: false,
                                      architecture: .x86_64, capabilities: [],
                                      perspectives: [], perspectiveID: "hybrid")
        XCTAssertTrue(plain.archChoices.isEmpty)
        XCTAssertNil(plain.symbolLoad)
        XCTAssertTrue(plain.isConnected)
        XCTAssertTrue(plain.canGoBack)

        let full = ToolbarModel.make(status: .disconnected, sessionTitle: nil, activity: activity, canGoBack: false, canGoForward: false,
                                     architecture: .x86_64, capabilities: [.dynamicArchSwitch, .symbolRelocation],
                                     perspectives: [], perspectiveID: "low-level")
        XCTAssertEqual(full.archChoices, ToolbarModel.switchableArchitectures)
        XCTAssertEqual(full.symbolLoad, .relocatable)
        XCTAssertEqual(full.architectureName, TargetArchitecture.x86_64.displayName)
        XCTAssertFalse(full.isConnected)
    }

    func testSymbolLoadKind() {
        XCTAssertNil(SymbolLoadKind.make(capabilities: [.rawConsole]))
        XCTAssertEqual(SymbolLoadKind.make(capabilities: [.debugSymbolLoading]), .debugSymbols)
        XCTAssertEqual(SymbolLoadKind.make(capabilities: [.symbolRelocation, .debugSymbolLoading]), .relocatable)
        XCTAssertTrue(SymbolLoadKind.relocatable.showsOffset)
        XCTAssertFalse(SymbolLoadKind.debugSymbols.showsOffset)
        XCTAssertTrue(SymbolLoadKind.debugSymbols.allowsBundles)
        XCTAssertFalse(SymbolLoadKind.relocatable.allowsBundles)
    }
}
