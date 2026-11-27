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
        XCTAssertTrue((button.value as? String ?? "").contains("|bubble:1"), "Speech bubble must retain its original opaque flat appearance")
        let coverage = (button.value as? String ?? "").components(separatedBy:"glass:").last?.split(separator:"|").first?.split(separator:"/").compactMap{Int($0)} ?? []
        XCTAssertEqual(coverage.count, 2, "No computed-style audit for " + id)
        if coverage.count == 2 {
            XCTAssertGreaterThanOrEqual(coverage[1], 2, "No functional surfaces in " + id)
            XCTAssertEqual(coverage[0], coverage[1], "Unpainted water surfaces in " + id)
            print("GLASS_COVERAGE \(id): \(coverage[0])/\(coverage[1])")
        }
    }
    private func awaitWaterMotion(_ mode: String, id: String, app: XCUIApplication) {
        let button=tab(id,in:app)
        let finished=XCTNSPredicateExpectation(predicate:NSPredicate(format:"value CONTAINS %@", "|motion:"+mode+","),object:button)
        XCTAssertEqual(XCTWaiter.wait(for:[finished],timeout:8),.completed,"Motion did not complete: "+mode)
        let parts=(button.value as? String ?? "").components(separatedBy:"|motion:").last?.split(separator:",") ?? []
        XCTAssertEqual(parts.count,4)
        if parts.count==4 {
            XCTAssertGreaterThan(Int(parts[1]) ?? 0,4,"No continuous frames")
            XCTAssertGreaterThan(Int(parts[2]) ?? 0,30,"Selector did not travel")
            XCTAssertGreaterThan(Int(parts[3]) ?? 0,115,"Droplet did not stretch")
            print("WATER_MOTION "+id+" "+parts.joined(separator:","))
        }
    }
    private func capture(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
    func testAxiosKeychainSurvivesRelaunch() {
        let app=XCUIApplication()
        app.launchArguments=["--axios-keychain-write"]
        app.launch()
        let label=app.staticTexts["axios.keychain.result"]
        XCTAssertTrue(label.waitForExistence(timeout:10))
        XCTAssertEqual(label.label,"KEYCHAIN_OK")
        app.terminate()
        app.launchArguments=["--axios-keychain-read"]
        app.launch()
        XCTAssertTrue(label.waitForExistence(timeout:10))
        XCTAssertEqual(label.label,"KEYCHAIN_OK")
        if label.label=="KEYCHAIN_OK" { print("AXIOS_KEYCHAIN_READ_OK") }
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
        awaitWaterMotion("drag",id:"trainer",app:app)
        capture("02-Trainer-after-drag-right")
        trainer.coordinate(withNormalizedOffset:center).press(forDuration:0.15,thenDragTo:cibo.coordinate(withNormalizedOffset:center))
        awaitWebTab("cibo", in: app)
        awaitWaterMotion("drag",id:"cibo",app:app)
        capture("03-Cibo-after-drag-left")
        for id in ["allenamento","studio","home"] {
            tab(id,in:app).tap()
            awaitWebTab(id,in:app)
            awaitWaterMotion("tap",id:id,app:app)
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
