import XCTest

final class CockpitTests: XCTestCase {
    @MainActor
    func testConnectionOptionsSettingsAndLayout() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()

        func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(element.waitForExistence(timeout: 12), "Missing \(element)", file:file, line:line)
            element.tap()
        }
        let connect = app.buttons["connect-or-start"]
        tap(app.buttons["cab-presets"])
        for n in 4...9 { XCTAssertTrue(app.buttons["view-\(n)"].waitForExistence(timeout:6)) }
        tap(app.buttons["view-5"])
        tap(connect)
        XCTAssertTrue(app.buttons["扫描电脑配对码"].waitForExistence(timeout: 8))
        tap(app.segmentedControls.buttons["蓝牙"])
        XCTAssertTrue(app.buttons["开始蓝牙广播"].waitForExistence(timeout: 6))
        tap(app.navigationBars.buttons["完成"])

        let settings = app.buttons["驾驶设置"]
        tap(settings)
        tap(app.segmentedControls.buttons["视角"])
        let center = app.segmentedControls.buttons["平滑回正"]
        tap(center)
        XCTAssertTrue(center.isSelected)
        tap(app.segmentedControls.buttons["触感"])
        XCTAssertTrue(app.switches.firstMatch.waitForExistence(timeout: 6))
        tap(app.navigationBars.buttons["完成"])
        tap(app.buttons["编辑按键布局"])
        tap(app.buttons["edit-slots"])
        XCTAssertTrue(app.navigationBars["按键库"].waitForExistence(timeout: 6))
        tap(app.segmentedControls.buttons["仅上排"])
        XCTAssertTrue(app.segmentedControls.buttons["仅上排"].isSelected)
        tap(app.segmentedControls.buttons["仅下排"])
        tap(app.segmentedControls.buttons["上下两排"])
        tap(app.buttons["slot-互动"])
        XCTAssertTrue(app.navigationBars["编辑按键"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["choose-vjoy"].exists)
        tap(app.navigationBars.buttons["back-to-keys"])
        tap(app.buttons["slot-左转"])
        tap(app.buttons["choose-vjoy"])
        tap(app.buttons["vjoy-1"])
        tap(app.navigationBars.buttons["完成"])
        tap(app.buttons["finish-layout"])
        XCTAssertTrue(connect.waitForExistence(timeout: 6))

        app.terminate()
        app.launch()
        tap(settings)
        tap(app.segmentedControls.buttons["视角"])
        XCTAssertTrue(center.waitForExistence(timeout: 5))
        XCTAssertTrue(center.isSelected, "Camera release setting should survive relaunch")
        // Leave a repeat run in its initial state.
        tap(app.segmentedControls.buttons["保持视角"])
        tap(app.navigationBars.buttons["完成"])
    }
}
