import XCTest

/// Goes through the main screens with the demo player and keeps a screenshot of each (CI publishes them).
final class CruxUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    private func keep(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testScreens() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting"]
        app.launch()
        let start = app.buttons["start"]
        XCTAssertTrue(start.waitForExistence(timeout: 15))
        keep(app, "1-drill")

        start.tap()
        sleep(5)
        keep(app, "2-set")
        sleep(4)
        keep(app, "3-set-later")

        let end = app.buttons["End set"].firstMatch
        if end.waitForExistence(timeout: 5) {
            end.tap()
            let confirm = app.alerts.firstMatch.buttons["End set"]
            if confirm.waitForExistence(timeout: 5) { confirm.tap() }
        }
        sleep(1)
        keep(app, "4-set-done")
        let done = app.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 5) { done.tap() }

        let activity = app.tabBars.buttons["Activity"]
        if activity.waitForExistence(timeout: 5) {
            activity.tap()
            sleep(1)
            keep(app, "5-activity")
        }
        let settings = app.tabBars.buttons["Settings"]
        if settings.waitForExistence(timeout: 5) {
            settings.tap()
            sleep(1)
            keep(app, "6-settings")
        }
        let drill = app.tabBars.buttons["Drill"]
        if drill.waitForExistence(timeout: 5) {
            drill.tap()
            let twelve = app.buttons["12 on my side"]
            if twelve.waitForExistence(timeout: 5) { twelve.tap() }
            sleep(1)
            keep(app, "7-drill-twelve")
        }
        let pods = app.buttons["0 pods ready. Open Pods."]
        if pods.waitForExistence(timeout: 5) {
            pods.tap()
            sleep(2)
            keep(app, "8-pods")
            let close = app.buttons["Done"].firstMatch
            if close.waitForExistence(timeout: 5) { close.tap() }
        }
        let camera = app.buttons["Camera not set up. Open Camera."]
        if camera.waitForExistence(timeout: 5) {
            camera.tap()
            sleep(2)
            keep(app, "9-camera")
        }
    }

    /// An element (or a group of them) whose label contains the text.
    private func labelled(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    func testHIIT() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-HIIT"]
        app.launch()
        let start = app.buttons["start"]
        XCTAssertTrue(start.waitForExistence(timeout: 15))
        keep(app, "hiit-1-drill")
        start.tap()

        XCTAssertTrue(labelled(app, "Round 1 of 3 ·").waitForExistence(timeout: 10))
        sleep(3)
        keep(app, "hiit-2-work")
        XCTAssertTrue(labelled(app, "Round 2 of 3 next").waitForExistence(timeout: 15))
        keep(app, "hiit-3-rest")

        // The rest's last three seconds: every pod flashes white for half of each second. Keep a screenshot taken while
        // the table says so before and after.
        let flash = labelled(app, "every pod flashes white")
        var flashed = false
        for _ in 0 ..< 3 where !flashed {
            guard flash.waitForExistence(timeout: 5) else { break }
            let shot = app.screenshot()
            if flash.exists {
                let a = XCTAttachment(screenshot: shot)
                a.name = "hiit-4-flash"
                a.lifetime = .keepAlways
                add(a)
                flashed = true
            } else {
                usleep(300_000)
            }
        }
        XCTAssertTrue(flashed)

        XCTAssertTrue(labelled(app, "Round 2 of 3 ·").waitForExistence(timeout: 10))
        sleep(2)
        keep(app, "hiit-5-round2")
        let end = app.buttons["End set"].firstMatch
        if end.waitForExistence(timeout: 5) {
            end.tap()
            let confirm = app.alerts.firstMatch.buttons["End set"]
            if confirm.waitForExistence(timeout: 5) { confirm.tap() }
        }
        XCTAssertTrue(labelled(app, "HIIT done").waitForExistence(timeout: 5))
        keep(app, "hiit-6-done")
        let done = app.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 5) { done.tap() }
        let activity = app.tabBars.buttons["Activity"]
        if activity.waitForExistence(timeout: 5) {
            activity.tap()
            let row = app.cells.firstMatch
            if row.waitForExistence(timeout: 5) {
                row.tap()
                sleep(1)
                keep(app, "hiit-7-detail")
            }
        }
    }

    func testDarkSet() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-Dark"]
        app.launch()
        let start = app.buttons["start"]
        XCTAssertTrue(start.waitForExistence(timeout: 15))
        keep(app, "dark-1-drill")
        start.tap()
        sleep(6)
        keep(app, "dark-2-set")
    }
}
