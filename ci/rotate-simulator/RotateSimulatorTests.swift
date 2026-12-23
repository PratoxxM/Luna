import XCTest

final class RotateSimulatorTests: XCTestCase {
    @MainActor
    func testTurnToLandscape() {
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertEqual(XCUIDevice.shared.orientation, .landscapeLeft)
    }
}
