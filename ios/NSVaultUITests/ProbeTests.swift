import XCTest

final class ProbeTests: XCTestCase {
    func testRealWebKitProbe() {
        let app = XCUIApplication()
        app.launchArguments.append("--web-probe")
        app.launch()
        let diagnostic = app.staticTexts["web-probe-result"]
        XCTAssertTrue(diagnostic.waitForExistence(timeout: 60))
        XCTAssertEqual(diagnostic.label, "WKWebView probe passed", diagnostic.value as? String ?? "")
    }
}
