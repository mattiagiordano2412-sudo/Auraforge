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
            let route = ["Cibo":"cibo","Palestra":"allenamento","Home":"home","Studio":"studio","Trainer":"trainer"][title]!
            let ack = app.staticTexts["forge.native.route"]
            let acknowledged = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@",route),object:ack)
            XCTAssertEqual(XCTWaiter.wait(for: [acknowledged], timeout: 25), .completed, "\(title): web route acknowledgement")
            let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: tab)
            XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 25), .completed, "\(title): selected native tab")
            capture("02-" + title)
        }
        let start=app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.70))
        let end=app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.25))
        start.press(forDuration:0.1,thenDragTo:end)
        capture("03-scroll-behind-system-bar")
        XCTAssertTrue(button("Home", in: app).exists)
        XCTAssertEqual(app.state,.runningForeground)
    }

    func testSolidTabBarKeepsHomeCentered() {
        let app = XCUIApplication()
        app.launchArguments = ["--forge-ui-qa", "--forge-ui-qa-solid"]
        app.launch()

        let web = app.webViews.firstMatch
        let home = web.buttons["Home"].firstMatch
        let food = web.buttons["Cibo"].firstMatch
        let trainer = web.buttons["Trainer"].firstMatch
        XCTAssertTrue(home.waitForExistence(timeout: 25))
        XCTAssertTrue(food.exists)
        XCTAssertTrue(trainer.exists)
        XCTAssertEqual(home.frame.midX, web.frame.midX, accuracy: 4)
        XCTAssertEqual(home.frame.midX - food.frame.midX, trainer.frame.midX - home.frame.midX, accuracy: 4)
        trainer.tap()
        XCTAssertTrue(web.textFields.firstMatch.waitForExistence(timeout: 10))
        home.tap()
        capture("04-solid-home")
    }
}
