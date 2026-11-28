import XCTest
import UIKit

final class AuraForgeUITests: XCTestCase {
    private func launch(reset: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--forge-ui-qa"] + (reset ? ["--forge-qa-reset"] : [])
        app.launch()
        XCTAssertTrue(app.buttons["dock.home"].waitForExistence(timeout: 25))
        return app
    }

    private func heading(_ name: String, in app: XCUIApplication) -> XCUIElement {
        app.staticTexts["heading." + name].firstMatch
    }

    private func screenshot(_ name: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    private func motion(_ mode: String, in element: XCUIElement) -> [Int] {
        let wait = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "|motion:" + mode + ","), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [wait], timeout: 8), .completed)
        let value = element.value as? String ?? ""
        let report = value.split(separator: "|").first { $0.hasPrefix("motion:") } ?? ""
        return report.split(separator: ",").dropFirst().compactMap { Int($0) }
    }

    func testFiveSurfacesAndNavigationMotion() {
        let app = launch()
        XCTAssertTrue(heading("AuraForge", in: app).waitForExistence(timeout: 12))
        screenshot("01 Home")
        let sections = [("cibo","Cibo"),("allenamento","Palestra"),("studio","Studio"),("trainer","Trainer"),("home","AuraForge")]
        for (id, title) in sections {
            app.buttons["dock." + id].tap()
            XCTAssertTrue(heading(title, in: app).waitForExistence(timeout: 8))
            if id != "home" { screenshot("Sezione " + title) }
        }
        let gym = app.buttons["dock.allenamento"]
        let trainer = app.buttons["dock.trainer"]
        gym.tap()
        let tap = motion("tap", in: gym)
        XCTAssertEqual(tap.count, 4)
        if tap.count == 4 {
            XCTAssertGreaterThan(tap[0], 3)
            XCTAssertGreaterThan(tap[1], 25)
            XCTAssertGreaterThan(tap[2], 107)
            XCTAssertLessThan(tap[3], 99)
        }
        gym.press(forDuration: 0.18, thenDragTo: trainer, withVelocity: .slow, thenHoldForDuration: 0.12)
        XCTAssertTrue(heading("Trainer", in: app).waitForExistence(timeout: 10))
        let drag = motion("drag", in: trainer)
        XCTAssertEqual(drag.count, 4)
        if drag.count == 4 {
            XCTAssertGreaterThan(drag[0], 4)
            XCTAssertGreaterThan(drag[1], 120)
            XCTAssertGreaterThan(drag[2], 107)
            XCTAssertLessThan(drag[3], 99)
        }
    }

    func testMascotPixelsAndPose() {
        let app = launch()
        let coach = app.descendants(matching: .any).matching(identifier: "forge.native.coach").firstMatch
        XCTAssertTrue(coach.waitForExistence(timeout: 12))
        let started = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "|"), object: coach)
        XCTAssertEqual(XCTWaiter.wait(for: [started], timeout: 8), .completed)
        let initial = coach.value as? String ?? ""
        let pixels = coach.screenshot().pngRepresentation
        let updated = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", initial), object: coach)
        XCTAssertEqual(XCTWaiter.wait(for: [updated], timeout: 8), .completed)
        XCTAssertNotEqual(coach.screenshot().pngRepresentation, pixels, "I pixel ripresi nell’area della mascotte devono cambiare")
        let pose = initial.components(separatedBy: "|").first ?? ""
        XCTAssertFalse(pose.isEmpty)
        let rotates = XCTNSPredicateExpectation(predicate: NSPredicate(format: "NOT (value BEGINSWITH %@)", pose + "|"), object: coach)
        XCTAssertEqual(XCTWaiter.wait(for: [rotates], timeout: 13), .completed)
        screenshot("Mascotte animata")
    }

    func testPreferencePersistenceAndTrayFallback() {
        let app = launch()
        app.buttons["surface.settings"].tap()
        let toggle = app.switches["settings.glass"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 8))
        XCTAssertEqual(toggle.value as? String, "1")
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "0"), object: toggle)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 8), .completed)
        screenshot("Impostazioni native")
        app.buttons["settings.done"].tap()
        let home = app.buttons["dock.home"]
        let solid = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "material:solid"), object: home)
        XCTAssertEqual(XCTWaiter.wait(for: [solid], timeout: 8), .completed)
        app.terminate()
        let restarted = launch(reset: false)
        let restored = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "material:solid"), object: restarted.buttons["dock.home"])
        XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 8), .completed)
        restarted.buttons["surface.settings"].tap()
        let restoredToggle = restarted.switches["settings.glass"]
        XCTAssertTrue(restoredToggle.waitForExistence(timeout: 8))
        let restoredSetting = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "0"), object: restoredToggle)
        XCTAssertEqual(XCTWaiter.wait(for: [restoredSetting], timeout: 8), .completed)
    }

    func testCoachShortcutsRotateAndDraftSurvives() {
        let app = launch()
        app.buttons["dock.trainer"].tap()
        XCTAssertTrue(heading("Trainer", in: app).waitForExistence(timeout: 10))
        let shortcuts = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "trainer.shortcut."))
        let first = shortcuts.allElementsBoundByIndex.map(\.identifier)
        XCTAssertEqual(first.count, 2)
        let input = app.descendants(matching: .any)["trainer.input"].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 7))
        input.tap()
        input.typeText("Bozza")
        XCTAssertTrue(String(describing: input.value ?? "").contains("Bozza"))
        let dismissKeyboard = app.buttons["trainer.keyboard.dismiss"]
        XCTAssertTrue(dismissKeyboard.waitForExistence(timeout: 6))
        dismissKeyboard.tap()
        let hiddenKeyboard = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.keyboards.firstMatch)
        XCTAssertEqual(XCTWaiter.wait(for: [hiddenKeyboard], timeout: 8), .completed)
        app.buttons["dock.home"].tap()
        XCTAssertTrue(heading("AuraForge", in: app).waitForExistence(timeout: 8))
        app.buttons["dock.trainer"].tap()
        XCTAssertTrue(heading("Trainer", in: app).waitForExistence(timeout: 10))
        let second = shortcuts.allElementsBoundByIndex.map(\.identifier)
        XCTAssertEqual(second.count, 2)
        XCTAssertNotEqual(first, second)
        XCTAssertTrue(String(describing: input.value ?? "").contains("Bozza"))
        screenshot("Trainer con bozza")
    }
}
