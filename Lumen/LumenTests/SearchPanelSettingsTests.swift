import XCTest
@testable import Lumen

final class SearchPanelSettingsTests: XCTestCase {
    func testRetryAfterShortcutConflict() throws {
        let suite = "SearchPanelSettingsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        var availableID: UInt32?
        var removed: [UInt32] = []
        let settings = SearchPanelSettings(
            defaults: defaults, register: { availableID },
            unregister: { removed.append($0) }, hide: {}
        )
        settings.start()
        settings.isEnabled = false
        XCTAssertTrue(removed.isEmpty)
        availableID = 42
        settings.isEnabled = true
        settings.isEnabled = false
        XCTAssertEqual(removed, [42])
    }

    func testToggleAndRelaunch() throws {
        let suite = "SearchPanelSettingsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        var registrations: UInt32 = 0
        var removed: [UInt32] = []
        var hides = 0
        func launch() -> SearchPanelSettings {
            let settings = SearchPanelSettings(
                defaults: defaults,
                register: { registrations += 1; return registrations },
                unregister: { removed.append($0) },
                hide: { hides += 1 }
            )
            settings.start()
            return settings
        }

        let first = launch()
        XCTAssertTrue(first.isEnabled)
        XCTAssertEqual(registrations, 1)
        first.isEnabled = false
        first.isEnabled = false
        XCTAssertEqual(removed, [1])
        XCTAssertEqual(hides, 1)

        let second = launch()
        XCTAssertFalse(second.isEnabled)
        XCTAssertEqual(registrations, 1)
        second.isEnabled = true
        second.isEnabled = true
        second.start()
        XCTAssertEqual(registrations, 2)
        second.isEnabled = false
        XCTAssertEqual(removed, [1, 2])
        XCTAssertEqual(hides, 2)
        second.isEnabled = true
        XCTAssertTrue(launch().isEnabled)
        XCTAssertEqual(registrations, 4)
    }
}
