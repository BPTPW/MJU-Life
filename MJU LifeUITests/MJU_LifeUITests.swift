import XCTest

@MainActor
final class MJU_LifeUITests: XCTestCase {
    private let app = XCUIApplication()

    private func start(demo: Bool, extraArguments: [String] = []) {
        continueAfterFailure = false
        app.launchArguments = ["--ui-test", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        if demo { app.launchArguments.append("--mju-example") }
        app.launchArguments += extraArguments
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["学习"].waitForExistence(timeout: 10))
    }

    private func tap(_ key: String) {
        let button = app.buttons[key].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5), "未找到按钮 \(key)")
        button.tap()
    }

    private func capture(_ name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    #if DEBUG
        func testReturnCheckInShowsMapWhileLoadingAndPullsToRefresh() {
            start(demo: true, extraArguments: ["--ui-test-check-in-loading"])
            app.tabBars.buttons["学工"].tap()
            tap("service-返校打卡")

            let placeholder = app.descendants(matching: .any)["checkInLoading"].firstMatch
            let map = app.descendants(matching: .any)["checkInMap"].firstMatch
            let title = app.staticTexts["闽江学院返校打卡"]

            XCTAssertTrue(placeholder.exists)
            XCTAssertTrue(map.exists)
            capture("打卡加载占位")
            XCTAssertTrue(title.waitForExistence(timeout: 6))
            XCTAssertFalse(app.navigationBars["返校打卡"].buttons["重新读取任务"].exists)
            capture("加载后的打卡范围")
            let window = app.descendants(matching: .any)["checkInWindow"].firstMatch
            let previousWindow = window.label

            // Drag in the scroll view's margin so the map does not interpret the gesture as a pan.
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.28))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.90))
            start.press(forDuration: 0.05, thenDragTo: end)
            XCTAssertTrue(title.waitForExistence(timeout: 6))
            XCTAssertTrue(map.exists)
            XCTAssertNotEqual(window.label, previousWindow)
        }

        func testExampleReturnCheckInWithAndWithoutPhoto() {
            start(demo: true, extraArguments: ["--ui-test-check-in-camera"])

            func selectPhotoMode(_ enabled: Bool) {
                app.tabBars.buttons["设置"].tap()
                app.swipeUp()
                let toggle = app.switches["debugCheckInPhoto"]
                for _ in 0 ..< 3 where !toggle.isHittable {
                    app.swipeUp()
                }
                XCTAssertTrue(toggle.isHittable)
                if (toggle.value as? String == "1") != enabled {
                    toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.90, dy: 0.5)).tap()
                }
                XCTAssertEqual(toggle.value as? String, enabled ? "1" : "0")
            }

            func openCheckIn() {
                app.tabBars.buttons["学工"].tap()
                tap("service-返校打卡")
                XCTAssertTrue(app.staticTexts["已在打卡范围内"].waitForExistence(timeout: 8))
            }

            func closeCheckIn() {
                app.navigationBars["返校打卡"].buttons.firstMatch.tap()
            }

            selectPhotoMode(false)
            openCheckIn()
            capture("定位打卡")
            tap("checkInAction")
            XCTAssertTrue(app.staticTexts["打卡成功"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["checkInAction"].isEnabled)
            capture("打卡成功")
            closeCheckIn()

            selectPhotoMode(true)
            openCheckIn()
            XCTAssertTrue(app.buttons["checkInAction"].label.contains("拍照打卡"))
            capture("拍照打卡")
            tap("checkInAction")
            capture("模拟相机")
            tap("checkInCapture")
            XCTAssertTrue(app.staticTexts["打卡成功"].waitForExistence(timeout: 5))
            closeCheckIn()
            openCheckIn()
            XCTAssertTrue(app.buttons["checkInAction"].isEnabled)
            closeCheckIn()
            selectPhotoMode(false)
        }

        func testDebugTimeCanBeAppliedAndRestored() {
            start(demo: false)
            app.tabBars.buttons["设置"].tap()
            let entry = app.buttons["debugTimeSettings"]
            if !entry.isHittable { app.swipeUp() }
            tap("debugTimeSettings")

            let restore = app.buttons["restoreSystemTime"]
            XCTAssertTrue(restore.waitForExistence(timeout: 5))
            XCTAssertFalse(restore.isEnabled)
            tap("applyDebugTime")
            XCTAssertTrue(restore.isEnabled)
            tap("restoreSystemTime")
            XCTAssertFalse(restore.isEnabled)
        }
    #endif

    func testParcelPickup() {
        start(demo: true)
        app.tabBars.buttons["生活"].tap()
        capture("生活入口")
        tap("service-快递取件")
        XCTAssertTrue(app.buttons["parcel-菜鸟驿站"].waitForExistence(timeout: 5))
        capture("取件码")
        tap("parcel-菜鸟驿站")
        XCTAssertTrue(app.staticTexts["DEMO0013806"].waitForExistence(timeout: 4))
        capture("取件详情")
        tap("closeParcelDetail")
        tap("身份码")
        XCTAssertTrue(app.images["identityImage"].waitForExistence(timeout: 5))
        capture("菜鸟身份码")
        tap("identity-多多驿站")
        tap("refreshIdentity")
        XCTAssertTrue(app.images["identityImage"].waitForExistence(timeout: 4))
        capture("多多身份码")
        tap("expandIdentity")
        XCTAssertTrue(app.buttons["closeIdentity"].waitForExistence(timeout: 4))
        capture("全屏条码")
        tap("closeIdentity")
        tap("账号绑定")
        capture("已绑定")
        tap("bind-如意邻里")
        tap("解除绑定")
        tap("bind-如意邻里")
        XCTAssertTrue(app.textFields["parcelPhone"].waitForExistence(timeout: 5))
        capture("短信登录")
        app.textFields["parcelPhone"].tap()
        app.textFields["parcelPhone"].typeText("1234")
        capture("登录键盘")
        app.swipeUp()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3))
        tap("closeParcelLogin")
        tap("身份码")
        let last = app.buttons["identity-如意邻里"]
        if !last.isHittable { app.buttons["identity-多多驿站"].swipeLeft() }
        tap("identity-如意邻里")
        tap("去绑定")
        XCTAssertTrue(app.buttons["bind-如意邻里"].exists)
    }

    func testEmptyParcelAccounts() {
        start(demo: false)
        app.tabBars.buttons["生活"].tap()
        tap("service-快递取件")
        tap("去绑定")
        tap("bind-多多驿站")
        XCTAssertTrue(app.textFields["parcelPhone"].waitForExistence(timeout: 4))
        capture("未绑定登录")
    }

    func testStudyAndViewPersistence() {
        start(demo: true)
        app.tabBars.buttons["学习"].tap()
        XCTAssertTrue(app.buttons["course-1-1"].waitForExistence(timeout: 6))
        capture("课程周表")
        tap("course-1-1")
        XCTAssertTrue(app.navigationBars["课程详情"].waitForExistence(timeout: 4))
        tap("dismissSheet")
        tap("nextWeek")
        tap("course-2-6")
        XCTAssertTrue(app.navigationBars["课程安排"].waitForExistence(timeout: 4))
        tap("dismissSheet")
        tap("weekPicker") // The same control returns to this week when away.
        tap("weekPicker")
        tap("week-10")
        tap("showExams")
        if !app.buttons["exam-0"].waitForExistence(timeout: 2) { tap("examViewMode") }
        XCTAssertTrue(app.buttons["exam-0"].waitForExistence(timeout: 5))
        capture("考试列表")
        tap("exam-0")
        XCTAssertTrue(app.navigationBars["考试详情"].waitForExistence(timeout: 4))
        tap("dismissSheet")
        tap("examViewMode")
        XCTAssertTrue(app.buttons["weekPicker"].waitForExistence(timeout: 5))
        capture("考试周表")
        app.terminate()
        start(demo: true)
        app.tabBars.buttons["学习"].tap()
        tap("showExams")
        XCTAssertTrue(app.buttons["weekPicker"].waitForExistence(timeout: 5))
        tap("examViewMode")
        XCTAssertTrue(app.buttons["exam-0"].waitForExistence(timeout: 4))
    }

    func testNewPages() {
        start(demo: true)
        tap("openMessages")
        XCTAssertFalse(app.buttons["全部已读"].exists)
        for category in ["调课", "考试", "成绩", "学工", "用电", "全部"] {
            tap("filter-" + category)
        }
        capture("消息")
        tap("filter-成绩")
        XCTAssertTrue(app.staticTexts["成绩公布 · 高等数学"].waitForExistence(timeout: 4))
        let dot = app.descendants(matching: .any)["newMessageDot"].firstMatch
        XCTAssertTrue(dot.waitForExistence(timeout: 3))
        app.navigationBars["消息"].buttons.firstMatch.tap()
        tap("openMessages")
        XCTAssertTrue(app.navigationBars["消息"].waitForExistence(timeout: 4))
        XCTAssertFalse(dot.exists)
        app.tabBars.buttons["学习"].tap()
        tap("成绩")
        XCTAssertTrue(app.buttons["grade-0"].waitForExistence(timeout: 4))
        capture("成绩")
        tap("grade-0")
        XCTAssertTrue(app.navigationBars["成绩详情"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["93"].exists)
        capture("成绩详情")
        tap("dismissGrade")
        app.tabBars.buttons["学工"].tap()
        capture("学工")
        tap("service-请假")
        XCTAssertTrue(app.navigationBars["请假"].waitForExistence(timeout: 4))
        tap("application-sample")
        XCTAssertTrue(app.navigationBars["申请详情"].waitForExistence(timeout: 4))
        capture("申请详情")
        tap("dismissApplication")
        tap("新建申请")
        XCTAssertTrue(app.navigationBars["新建请假"].waitForExistence(timeout: 4))
        capture("新建请假")
        XCTAssertFalse(app.buttons["选择时间"].exists)
        XCTAssertTrue(app.datePickers.firstMatch.waitForExistence(timeout: 4))
        tap("dismissApplication")
        app.tabBars.buttons["生活"].tap()
        XCTAssertFalse(app.buttons["service-乐爽设备"].exists)
        tap("service-小依洗衣机")
        XCTAssertTrue(app.navigationBars["小依洗衣机"].waitForExistence(timeout: 4))
    }

    func testDepartureForm() {
        start(demo: true)
        app.tabBars.buttons["学工"].tap()
        tap("service-假期去向登记")
        tap("新建申请")
        XCTAssertTrue(app.navigationBars["新建假期去向登记"].waitForExistence(timeout: 4))
        capture("离校登记")
        tap("region-0")
        tap("福建省")
        tap("region-1")
        tap("福州市")
        tap("region-2")
        tap("闽侯县")
        capture("离校地区")
        tap("dismissApplication")
    }

    func testGuestLifeAndLogin() {
        start(demo: false)
        capture("活动首页")
        tap("loginInvitation")
        XCTAssertTrue(app.secureTextFields["studentPassword"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["submitLogin"].isEnabled)
        capture("统一认证")
        tap("dismissSheet")
        app.tabBars.buttons["生活"].tap()
        capture("生活主页")
        tap("powerEntry")
        XCTAssertTrue(app.navigationBars["选择宿舍"].waitForExistence(timeout: 4))
        tap("dismissSheet")
        tap("service-亚都直饮水")
        XCTAssertTrue(app.navigationBars["亚都直饮水"].waitForExistence(timeout: 4))
        tap("dismissSheet")
        tap("service-洗烘计时")
        tap("startTimer")
        XCTAssertTrue(app.staticTexts["洗衣计时"].waitForExistence(timeout: 4) ||
            app.buttons.matching(NSPredicate(format: "label CONTAINS '洗衣进行中'")).firstMatch.exists)
        capture("计时中")
        app.buttons.matching(NSPredicate(format: "label CONTAINS '洗衣进行中'")).firstMatch.tap()
        tap("stopTimer")
        tap("确认结束计时")
        XCTAssertTrue(app.buttons["loginInvitation"].waitForExistence(timeout: 5))
        app.tabBars.buttons["设置"].tap()
        XCTAssertTrue(app.buttons["loginSettings"].waitForExistence(timeout: 5))
        capture("设置主页")
        tap("loginSettings")
        XCTAssertTrue(app.textFields["studentID"].waitForExistence(timeout: 4))
        tap("dismissSheet")
    }
}
