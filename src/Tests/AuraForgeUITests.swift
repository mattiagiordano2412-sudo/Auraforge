import XCTest

final class AuraForgeUITests: XCTestCase {
    private func button(_ title: String, in app: XCUIApplication) -> XCUIElement {
        app.tabBars.buttons[title]
    }
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    func testIsolatedKeychainAcrossLaunches() {
        let app = XCUIApplication()
        for argument in ["--axios-keychain-write", "--axios-keychain-read"] {
            app.launchArguments = [argument]
            app.launch()
            let result = app.staticTexts["axios.keychain.result"]
            XCTAssertTrue(result.waitForExistence(timeout: 12))
            XCTAssertEqual(result.label, "KEYCHAIN_OK")
            app.terminate()
        }
    }
    func testSystemTabBarNavigation() {
        let app = XCUIApplication()
        app.launchArguments = ["--forge-ui-qa"]
        app.launch()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 25))
        XCTAssertTrue(button("Home", in: app).waitForExistence(timeout: 20))
        capture("01-system-home")
        for title in ["Cibo", "Palestra", "Studio", "Trainer", "Home"] {
            let tab = button(title, in: app)
            XCTAssertTrue(tab.exists, title)
            tab.tap()
            let expected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: tab)
            XCTAssertEqual(XCTWaiter.wait(for: [expected], timeout: 8), .completed)
            let route = ["Cibo":"cibo","Palestra":"allenamento","Home":"home","Studio":"studio","Trainer":"trainer"][title]!
            let ack = app.staticTexts["forge.native.route"]
            let acknowledged = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@",route),object:ack)
            XCTAssertEqual(XCTWaiter.wait(for:[acknowledged],timeout:10),.completed,"Web route acknowledgement")
            capture("02-" + title)
        }
        let start=app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.70))
        let end=app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.25))
        start.press(forDuration:0.1,thenDragTo:end)
        capture("03-scroll-behind-system-bar")
        XCTAssertTrue(button("Home", in: app).exists)
        XCTAssertEqual(app.state,.runningForeground)
    }
    func testWorkoutScrollReachesActionsUnderSystemTabBar() {
        let app = XCUIApplication()
        app.launchArguments = ["--forge-ui-qa", "--forge-ui-qa-long-workout"]
        app.launch()
        let gym = button("Palestra", in: app)
        XCTAssertTrue(gym.waitForExistence(timeout: 25))
        gym.tap()

        let web = app.webViews.firstMatch
        let exerciseLabel = web.staticTexts["Panca piana serie 1"]
        let exerciseButton = web.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Panca piana serie 1")).firstMatch
        let exerciseElement = web.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", "Panca piana serie 1")).firstMatch
        let loaded = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            exerciseLabel.exists || exerciseButton.exists || exerciseElement.exists
        }, object: nil)
        let route = app.staticTexts["forge.native.route"]
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "allenamento"), object: route)], timeout: 15), .completed, "Palestra route acknowledgment")
        capture("workout-long-plan-before-scroll")
        let loadResult = XCTWaiter.wait(for: [loaded], timeout: 15)
        if loadResult != .completed {
            // Preserve the actual iOS accessibility hierarchy if the fixture is
            // visually present but represented differently by WebKit or UIKit.
            let tree = XCTAttachment(string:web.debugDescription)
            tree.name = "workout-long-plan-accessibility-tree"
            tree.lifetime = .keepAlways
            add(tree)
        }
        XCTAssertEqual(loadResult, .completed, "Long workout fixture must appear in the accessibility tree")
        let ranked = web.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Muscle Ranked")).firstMatch
        XCTAssertFalse(ranked.isHittable, "The end of the long workout must require scrolling")
        for _ in 0..<7 {
            if ranked.isHittable { break }
            let start = web.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.76))
            let end = web.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.24))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        XCTAssertTrue(ranked.isHittable, "You should be able to scroll past the last exercise and reach Ranked")
        ranked.tap()
        XCTAssertTrue(web.staticTexts["Mappa muscolare"].waitForExistence(timeout: 8))
        capture("04-workout-scroll-and-ranked")
    }
}
