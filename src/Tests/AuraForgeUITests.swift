import XCTest

final class AuraForgeUITests: XCTestCase {
    private func tab(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons["dock." + id]
    }
    private func awaitWebTab(_ id: String, in app: XCUIApplication) {
        let button = tab(id, in: app)
        XCTAssertTrue(button.waitForExistence(timeout: 20), "Native tab missing: " + id)
        let confirmed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value BEGINSWITH %@", "web-selected|glass:"), object: button)
        XCTAssertEqual(XCTWaiter.wait(for:[confirmed],timeout:12), .completed, "Web screen did not acknowledge " + id)
        let coverage = (button.value as? String ?? "").components(separatedBy:"glass:").last?.split(separator:"/").compactMap{Int($0)} ?? []
        XCTAssertEqual(coverage.count, 2, "No computed-style audit for " + id)
        if coverage.count == 2 {
            XCTAssertGreaterThanOrEqual(coverage[1], 2, "No functional surfaces in " + id)
            XCTAssertEqual(coverage[0], coverage[1], "Unpainted water surfaces in " + id)
            print("GLASS_COVERAGE \(id): \(coverage[0])/\(coverage[1])")
        }
    }
    private func capture(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
    func testNativeDockTapAndDrag() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["--forge-ui-qa"]
        app.launch()
        awaitWebTab("home", in: app)
        capture("01-Home-native")
        let home = tab("home", in: app)
        let trainer = tab("trainer", in: app)
        let cibo = tab("cibo", in: app)
        let center = CGVector(dx:0.5,dy:0.5)
        home.coordinate(withNormalizedOffset:center).press(forDuration:0.15,thenDragTo:trainer.coordinate(withNormalizedOffset:center))
        awaitWebTab("trainer", in: app)
        capture("02-Trainer-after-drag-right")
        trainer.coordinate(withNormalizedOffset:center).press(forDuration:0.15,thenDragTo:cibo.coordinate(withNormalizedOffset:center))
        awaitWebTab("cibo", in: app)
        capture("03-Cibo-after-drag-left")
        for id in ["allenamento","studio","home"] {
            tab(id,in:app).tap()
            awaitWebTab(id,in:app)
            capture("04-" + id + "-after-tap")
        }
        // Scroll from within the web view, not from the floating native dock.
        let start=app.coordinate(withNormalizedOffset:CGVector(dx:0.50,dy:0.70))
        let end=app.coordinate(withNormalizedOffset:CGVector(dx:0.50,dy:0.25))
        start.press(forDuration:0.12,thenDragTo:end)
        capture("05-Home-scroll-down")
        end.press(forDuration:0.12,thenDragTo:start)
        capture("06-Home-scroll-up")
        awaitWebTab("home",in:app)
        XCTAssertEqual(app.state,.runningForeground)
    }
}
