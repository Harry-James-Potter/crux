import UIKit
import XCTest

/// Goes through the main screens with the demo player and keeps a screenshot of each (CI publishes them).
final class CruxUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    private var iPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    private func keep(_ app: XCUIApplication, _ name: String) {
        // The screen's own picture: the app's comes out turned on an iPad in landscape.
        let shot = XCTAttachment(screenshot: XCUIDevice.shared.orientation.isLandscape ? XCUIScreen.main.screenshot() : app.screenshot())
        shot.name = (iPad ? "ipad-" : "") + name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// A tab, in the tab bar (or wherever the iPad shows its tabs).
    @discardableResult
    private func openTab(_ app: XCUIApplication, _ name: String) -> Bool {
        let inBar = app.tabBars.buttons[name]
        if inBar.waitForExistence(timeout: 5) {
            inBar.tap()
            return true
        }
        let button = app.buttons[name].firstMatch
        guard button.waitForExistence(timeout: 3) else { return false }
        button.tap()
        return true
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

        if openTab(app, "Activity") {
            sleep(1)
            keep(app, "5-activity")
        }
        if openTab(app, "Settings") {
            sleep(1)
            keep(app, "6-settings")
        }
        if openTab(app, "Drill") {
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
            // Crux looks for the table (a drawn one in the UI tests) and puts its corners on it, to adjust.
            let use = app.buttons["useCorners"]
            XCTAssertTrue(use.waitForExistence(timeout: 20))
            sleep(1)
            keep(app, "9-camera")
            use.tap()
            sleep(2)
            keep(app, "10-drill-camera")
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

        // While a set plays, the screen changes 60 times a second and each query or screenshot can take a few seconds:
        // wait for each state rather than for a time.
        XCTAssertTrue(labelled(app, "Round 1 of 3 ·").waitForExistence(timeout: 15))
        keep(app, "hiit-2-work")
        XCTAssertTrue(labelled(app, "Round 2 of 3 next").waitForExistence(timeout: 30))
        keep(app, "hiit-3-rest")
        XCTAssertTrue(labelled(app, "Round 2 of 3 ·").waitForExistence(timeout: 30))
        keep(app, "hiit-4-round2")
        let end = app.buttons["End set"].firstMatch
        if end.waitForExistence(timeout: 5) {
            end.tap()
            let confirm = app.alerts.firstMatch.buttons["End set"]
            if confirm.waitForExistence(timeout: 5) { confirm.tap() }
        }
        XCTAssertTrue(labelled(app, "HIIT done").waitForExistence(timeout: 40))
        keep(app, "hiit-5-done")
        let done = app.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 5) { done.tap() }
        if openTab(app, "Activity") {
            let row = app.cells.firstMatch
            if row.waitForExistence(timeout: 5) {
                row.tap()
                sleep(1)
                keep(app, "hiit-6-detail")
            }
        }
    }

    /// Following a set: the app follows its own, through the wire format as the network would carry it.
    func testFollowing() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-Following"]
        app.launch()
        let start = app.buttons["start"]
        XCTAssertTrue(start.waitForExistence(timeout: 15))
        // The app follows its own set: the device it follows is this one.
        let host = iPad ? "iPad" : "iPhone"
        XCTAssertTrue(labelled(app, "Following \(host)").waitForExistence(timeout: 15))
        keep(app, "follow-1-drill")
        start.tap()
        let pause = app.buttons["Pause"]
        if !pause.waitForExistence(timeout: 20), start.exists {
            // A tap can go missing while the link settles: once more.
            start.tap()
        }
        XCTAssertTrue(pause.waitForExistence(timeout: 20))
        XCTAssertTrue(labelled(app, "What the camera sees").waitForExistence(timeout: 15))
        sleep(4)
        keep(app, "follow-2-set")
        if iPad {
            // On a stand by the table, the iPad may well be on its side.
            XCUIDevice.shared.orientation = .landscapeLeft
            sleep(3)
            keep(app, "follow-2-set-landscape")
            XCUIDevice.shared.orientation = .portrait
            sleep(2)
        }
        pause.tap()
        let resume = app.buttons["Resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 15))
        keep(app, "follow-3-paused")
        resume.tap()
        XCTAssertTrue(pause.waitForExistence(timeout: 15))
        let end = app.buttons["End set"].firstMatch
        if end.waitForExistence(timeout: 5) {
            end.tap()
            let confirm = app.alerts.firstMatch.buttons["End set"]
            if confirm.waitForExistence(timeout: 5) { confirm.tap() }
        }
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 20))
        done.tap()
        XCTAssertTrue(openTab(app, "Settings"))
        let following = app.buttons["Following \(host)"].firstMatch
        for _ in 0 ..< 4 where !following.exists { app.swipeUp() }
        if following.waitForExistence(timeout: 10) {
            following.tap()
            sleep(2)
            keep(app, "follow-4-sheet")
        }
    }

    /// The opening: Crux's stars on the night sky, then the drill page after a tap.
    func testLaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-Launch"]
        app.launch()
        let opening = app.descendants(matching: .any)["launch"]
        XCTAssertTrue(opening.waitForExistence(timeout: 10))
        sleep(2)
        keep(app, "0-launch")
        opening.tap()
        XCTAssertTrue(app.buttons["start"].waitForExistence(timeout: 10))
    }

    /// Progress, over sets played on the last weeks; a set's page with its points, ball by ball.
    func testProgress() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-History"]
        app.launch()
        XCTAssertTrue(app.buttons["start"].waitForExistence(timeout: 20))
        if iPad { keep(app, "progress-0-drill") }
        XCTAssertTrue(openTab(app, "Progress"))
        XCTAssertTrue(labelled(app, "Score per set").waitForExistence(timeout: 10))
        keep(app, "progress-1")
        // A player of the games: their turns, apart from your sets.
        let whose = app.buttons["player"]
        if whose.waitForExistence(timeout: 5) {
            whose.tap()
            let other = app.buttons["Player 1"]
            if other.waitForExistence(timeout: 5) {
                other.tap()
                sleep(2)
                keep(app, "progress-0-player")
                whose.tap()
                let mine = app.buttons["Your sets"]
                if mine.waitForExistence(timeout: 5) { mine.tap() }
                sleep(1)
            }
        }
        app.swipeUp()
        sleep(1)
        keep(app, "progress-2")
        app.swipeUp()
        sleep(1)
        keep(app, "progress-3")
        if iPad {
            XCUIDevice.shared.orientation = .landscapeLeft
            sleep(2)
            app.swipeDown()
            app.swipeDown()
            sleep(1)
            keep(app, "progress-4-landscape")
            XCUIDevice.shared.orientation = .portrait
            sleep(2)
        }
        XCTAssertTrue(openTab(app, "Activity"))
        let row = app.cells.firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        keep(app, "progress-5-activity")
        row.tap()
        sleep(1)
        keep(app, "progress-6-set")
        app.swipeUp()
        app.swipeUp()
        sleep(1)
        keep(app, "progress-7-balls")
    }

    /// A game of two demo players: the drill page, the players, the warm-up, a turn, the changeover, the results, the
    /// high scores, and the game in Activity. A turn's states pass quickly while the screen changes 60 times a second, so
    /// only the game's start and its end are required; the screens in between are kept when caught.
    func testGame() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-Game"]
        app.launch()
        let start = app.buttons["start"]
        XCTAssertTrue(start.waitForExistence(timeout: 15))
        keep(app, "game-1-drill")
        let players = app.buttons["players"]
        if players.waitForExistence(timeout: 5) {
            players.tap()
            sleep(1)
            keep(app, "game-2-players")
            let done = app.buttons["Done"].firstMatch
            if done.waitForExistence(timeout: 5) { done.tap() }
            sleep(1)
        }
        start.tap()
        // Five balls of warm-up (-Game), then the turn counts.
        XCTAssertTrue(labelled(app, "Player 1 ·").waitForExistence(timeout: 20))
        keep(app, "game-3-warm-up")
        if labelled(app, "Player 1 · Level").waitForExistence(timeout: 30) {
            sleep(3)
            keep(app, "game-4-turn")
        }
        if labelled(app, "Next: Player 2").waitForExistence(timeout: 150) { keep(app, "game-5-changeover") }
        if labelled(app, "Player 2 · Level").waitForExistence(timeout: 30) { keep(app, "game-6-player-2") }
        XCTAssertTrue(labelled(app, "Game over").waitForExistence(timeout: 300))
        sleep(1)
        keep(app, "game-7-over")
        let done = app.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 5) { done.tap() }
        sleep(1)
        let high = app.buttons["highScores"]
        if high.waitForExistence(timeout: 5) {
            high.tap()
            sleep(1)
            keep(app, "game-8-high-scores")
            let close = app.buttons["Done"].firstMatch
            if close.waitForExistence(timeout: 5) { close.tap() }
            sleep(1)
        }
        if openTab(app, "Activity") {
            let row = app.cells.firstMatch
            if row.waitForExistence(timeout: 5) {
                row.tap()
                sleep(1)
                keep(app, "game-9-detail")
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
