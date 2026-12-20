import XCTest

final class MenuBarTests: XCTestCase {
    @MainActor
    func testIconIsInTheMenuBar() {
        let app = XCUIApplication()
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.statusItems["DEV MenuMan"].waitForExistence(timeout: 10), app.debugDescription)
    }
}
