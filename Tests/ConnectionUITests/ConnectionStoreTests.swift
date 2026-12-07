import XCTest
import SwiftUI
import DebuggerCore
@testable import ConnectionUI

final class ConnectionStoreTests: XCTestCase {
    private func freshDefaults() -> UserDefaults {
        UserDefaults(suiteName: "archer-tests-\(UUID().uuidString)")!
    }

    @MainActor
    func testConnectionRestoreFallsBackToRegisteredBackend() {
        var saved = TargetConnectionConfig(backendID: "gone", settings: ["fixtureID": .string("x86_64-kernel-paging")])
        let data = try! JSONEncoder().encode(saved)
        let restored = ConnectionStore.restoredConfig(from: data, availableBackendIDs: ["gdb", "mock"])
        XCTAssertEqual(restored.backendID, "gdb")
        XCTAssertEqual(restored.settings, saved.settings)       // other backends' settings survive

        saved.backendID = "mock"
        let kept = ConnectionStore.restoredConfig(from: try! JSONEncoder().encode(saved), availableBackendIDs: ["gdb", "mock"])
        XCTAssertEqual(kept.backendID, "mock")

        XCTAssertEqual(ConnectionStore.restoredConfig(from: nil, availableBackendIDs: ["gdb"]).backendID, "gdb")
        XCTAssertEqual(ConnectionStore.restoredConfig(from: Data("junk".utf8), availableBackendIDs: []).backendID, "mock")
    }

    @MainActor
    func testConnectionSavePersistsButUseDoesNot() {
        let defaults = freshDefaults()
        let store = ConnectionStore(registry: BackendRegistry(), defaults: defaults)
        store.save(TargetConnectionConfig(backendID: "saved"))
        store.use(TargetConnectionConfig(backendID: "cli-only"))
        XCTAssertEqual(store.config.backendID, "cli-only")

        let reloaded = ConnectionStore(registry: BackendRegistry(), defaults: defaults)
        XCTAssertEqual(reloaded.config.backendID, "mock")      // "saved" isn't registered → fallback
        let data = defaults.data(forKey: ConnectionStore.savedConfigKey)
        XCTAssertEqual(try? JSONDecoder().decode(TargetConnectionConfig.self, from: XCTUnwrap(data)).backendID, "saved")
    }

    @MainActor
    func testConnectSavesTheConfigAndHandsItToTheHost() {
        let defaults = freshDefaults()
        let store = ConnectionStore(registry: BackendRegistry(), defaults: defaults)
        let config = TargetConnectionConfig(backendID: "picked")
        var connected: [TargetConnectionConfig] = []
        let draft = Binding.constant(config)

        store.handle(.clearTestResult, draft: draft, onConnect: { connected.append($0) })
        XCTAssertEqual(connected, [])

        store.handle(.connect(config), draft: draft, onConnect: { connected.append($0) })
        XCTAssertEqual(connected, [config])
        XCTAssertEqual(store.config, config)
        XCTAssertNil(store.lastTestResult)
        XCTAssertNotNil(defaults.data(forKey: ConnectionStore.savedConfigKey), "saved for the next launch")
    }

    @MainActor
    func testFormReflectsStoreAndStatus() {
        let store = ConnectionStore(registry: BackendRegistry(), defaults: freshDefaults())
        let form = store.form(for: TargetConnectionConfig(backendID: "mock"), status: .running)
        XCTAssertEqual(form.backendID, "mock")
        XCTAssertFalse(form.details.canFetch, "no details probe while a session is live")
        XCTAssertTrue(store.form(for: TargetConnectionConfig(backendID: "mock"), status: .disconnected).details.canFetch)
    }
}
