import XCTest
@testable import LunaMobile

@MainActor
final class MobileShellAndAudioRouteTests: XCTestCase {
    func testMobileTypographyRespectsMinimumFloor() {
        for entry in LunaTheme.Font.allFixedPointSizes {
            XCTAssertGreaterThanOrEqual(
                entry.size,
                11.0,
                "Mobile font role '\(entry.role)' must be >= 11 pt"
            )
        }
    }

    func testMobileTabsAndPlatformIdentity() {
        XCTAssertEqual(MobileTab.allCases.map(\.title), ["Hjem", "Utforsk", "Bibliotek", "Søk", "Innstillinger"])
        XCTAssertEqual(DeviceHardwareCapabilities.clientPlatform, "ios")
        XCTAssertEqual(DeviceHardwareCapabilities.clientDeviceKind, "mobile")
    }

    func testCoordinatorClassifiesCurrentRouteAndPreservesOverrideStore() {
        let store = PlayerAudioSessionCoordinator.shared.binauralPreferenceStore
        let uid = "test-sonos-ace-uid"
        defer { store.setOverride(.auto, forPortUID: uid) }

        store.setOverride(.alwaysOn, forPortUID: uid)
        XCTAssertEqual(store.override(forPortUID: uid), .alwaysOn)
        let summary = PlayerAudioSessionCoordinator.shared.activeRouteClassification()
        XCTAssertFalse(summary.shortBadgeLabel.isEmpty)
    }
}
