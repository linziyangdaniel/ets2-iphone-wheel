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
        let views=[4,7,5,8,9,6].map { app.buttons["view-\($0)"] }
        let left=app.staticTexts["drive-左侧快捷键"]
        let enter=app.staticTexts["drive-互动"]
        XCTAssertTrue(views[0].waitForExistence(timeout:12))
        XCTAssertEqual(left.label,"地图")
        XCTAssertEqual(enter.label,"Enter")
        let firstY=views[0].frame.midY
        let sideBottom=max(left.frame.maxY,enter.frame.maxY)
        var previous:CGFloat=0
        for view in views {
            XCTAssertTrue(view.isHittable)
            let frame=view.frame
            XCTAssertGreaterThan(frame.minX,previous)
            XCTAssertEqual(frame.midY,firstY,accuracy:2)
            XCTAssertGreaterThan(frame.minY,sideBottom)
            previous=frame.maxX
        }
        tap(views[2])
        XCTAssertTrue(views[3].isHittable)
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
        tap(app.segmentedControls.buttons["按键"])
        XCTAssertTrue(app.switches["settings-view-strip"].firstMatch.waitForExistence(timeout: 8))
        tap(app.navigationBars.buttons["完成"])
        tap(app.buttons["编辑按键布局"])
        tap(app.buttons["edit-slots"])
        XCTAssertTrue(app.navigationBars["按键库"].waitForExistence(timeout: 6))
        tap(app.segmentedControls.buttons["仅上排"])
        XCTAssertTrue(app.segmentedControls.buttons["仅上排"].isSelected)
        tap(app.segmentedControls.buttons["仅下排"])
        tap(app.segmentedControls.buttons["上下两排"])
        tap(app.buttons["toggle-views"])
        tap(app.buttons["toggle-enter"])
        tap(app.buttons["slot-左侧快捷键"])
        tap(app.buttons["choose-action"])
        tap(app.buttons["action-左转"])
        tap(app.navigationBars.buttons["back-to-keys"])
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
        XCTAssertEqual(left.label,"左转")
        XCTAssertFalse(enter.exists)
        XCTAssertFalse(views[0].exists)

        app.terminate()
        app.launch()
        XCTAssertTrue(left.waitForExistence(timeout:12))
        XCTAssertEqual(left.label,"左转")
        XCTAssertFalse(enter.exists)
        XCTAssertFalse(views[0].exists)
        tap(app.buttons["编辑按键布局"])
        tap(app.buttons["edit-slots"])
        tap(app.buttons["toggle-views"])
        tap(app.buttons["toggle-enter"])
        tap(app.buttons["toggle-left"])
        tap(app.navigationBars.buttons["完成"])
        tap(app.buttons["finish-layout"])
        XCTAssertTrue(views[5].waitForExistence(timeout:6))
        XCTAssertTrue(enter.exists)
        XCTAssertFalse(left.exists)
        tap(settings)
        tap(app.segmentedControls.buttons["视角"])
        XCTAssertTrue(center.waitForExistence(timeout: 5))
        XCTAssertTrue(center.isSelected, "Camera release setting should survive relaunch")
        // Leave a repeat run in its initial state.
        tap(app.segmentedControls.buttons["保持视角"])
        tap(app.navigationBars.buttons["完成"])
        tap(app.buttons["编辑按键布局"])
        tap(app.buttons["edit-slots"])
        tap(app.buttons["slot-左侧快捷键"])
        let reset=app.buttons["恢复全部布局和映射"]
        if !reset.isHittable {app.swipeUp()}
        tap(reset)
        tap(app.buttons["恢复默认值"])
        tap(app.navigationBars.buttons["完成"])
        tap(app.buttons["finish-layout"])
        XCTAssertTrue(left.waitForExistence(timeout:6))
        XCTAssertEqual(left.label,"地图")
    }
}
