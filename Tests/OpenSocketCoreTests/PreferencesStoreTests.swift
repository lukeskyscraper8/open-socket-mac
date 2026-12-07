import XCTest
@testable import OpenSocketCore

final class PreferencesStoreTests: XCTestCase {
    func testPreferencesPersistAcrossInstances() {
        let suiteName = "com.example.open-socket.tests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create isolated UserDefaults suite")
            return
        }
        defer {
            defaults.removePersistentDomain(forName: suiteName)
        }

        let store = PreferencesStore(defaults: defaults)
        XCTAssertTrue(store.pinnedPorts.isEmpty)
        XCTAssertTrue(store.hiddenPorts.isEmpty)
        XCTAssertTrue(store.hiddenProcesses.isEmpty)
        XCTAssertFalse(store.showSystemPorts)
        XCTAssertTrue(store.showPortCountInMenuBar)
        XCTAssertTrue(store.appsSectionExpanded)

        store.togglePin(port: 3000)
        store.togglePin(port: 5173)
        store.togglePin(port: 5173) // unpin
        store.hide(port: 7000)
        store.hideProcess("example-mcp")
        store.showSystemPorts = true
        store.showPortCountInMenuBar = false
        store.appsSectionExpanded = false

        let reloaded = PreferencesStore(defaults: defaults)
        XCTAssertEqual(reloaded.pinnedPorts, [3000])
        XCTAssertEqual(reloaded.hiddenPorts, [7000])
        XCTAssertEqual(reloaded.hiddenProcesses, ["example-mcp"])
        XCTAssertTrue(reloaded.showSystemPorts)
        XCTAssertFalse(reloaded.showPortCountInMenuBar)
        XCTAssertFalse(reloaded.appsSectionExpanded)

        reloaded.unhide(port: 7000)
        reloaded.unhideProcess("example-mcp")
        let reloadedAfterUnhide = PreferencesStore(defaults: defaults)
        XCTAssertTrue(reloadedAfterUnhide.hiddenPorts.isEmpty)
        XCTAssertTrue(reloadedAfterUnhide.hiddenProcesses.isEmpty)
    }
}
