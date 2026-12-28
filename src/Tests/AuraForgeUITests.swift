import XCTest
import UIKit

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
    private func profileField(in web: XCUIElement) -> XCUIElement {
        web.textFields.matching(NSPredicate(format:"label == %@ OR identifier == %@", "Nome", "profileName")).firstMatch
    }
    private func captureTree(_ name:String,in web:XCUIElement) {
        let attachment = XCTAttachment(string:web.debugDescription)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    func testNativeArchiveSettingsAcrossProcessRelaunch() {
        let app = XCUIApplication()
        let scope = "--forge-persistence-qa=" + UUID().uuidString
        let newName = "QASavedName"
        app.launchArguments = [scope,"--forge-persistence-seed"]
        app.launch()
        var web = app.webViews.firstMatch
        var settings = web.buttons["Impostazioni"]
        guard settings.waitForExistence(timeout:25) else {
            XCTFail("Isolated archive fixture did not reach Home");return
        }
        settings.tap()
        let nameField = profileField(in:web)
        guard nameField.waitForExistence(timeout:15) else {
            captureTree("native-archive-name-field-missing",in:web)
            XCTFail("Profile name field unavailable");return
        }
        // WebKit can expose a placeholder as an empty field’s AX value.
        let initialValue = nameField.value as? String ?? ""
        XCTAssertTrue(initialValue.isEmpty || initialValue == "Nome", "Fresh isolated fixture")
        for _ in 0..<4 {
            if nameField.isHittable { break }
            let start = web.coordinate(withNormalizedOffset:CGVector(dx:0.56,dy:0.70))
            let end = web.coordinate(withNormalizedOffset:CGVector(dx:0.56,dy:0.35))
            start.press(forDuration:0.05,thenDragTo:end)
        }
        guard nameField.isHittable else { captureTree("native-archive-name-field-offscreen",in:web);XCTFail("Profile name not reachable");return }
        nameField.tap()
        nameField.typeText(newName)
        XCTAssertEqual(nameField.value as? String,newName)

        // Dismiss the keyboard and scroll the sheet (not the native tab bar).
        let heading = web.staticTexts["Impostazioni"]
        if heading.isHittable { heading.tap() }
        else {
            let subtitle = web.staticTexts["Profilo & obiettivi"]
            if subtitle.isHittable { subtitle.tap() }
        }
        let save = web.buttons["Salva impostazioni"]
        for _ in 0..<10 {
            if save.isHittable { break }
            let start = web.coordinate(withNormalizedOffset:CGVector(dx:0.56,dy:0.55))
            let end = web.coordinate(withNormalizedOffset:CGVector(dx:0.56,dy:0.25))
            start.press(forDuration:0.05,thenDragTo:end)
        }
        guard save.isHittable else { captureTree("native-archive-save-offscreen",in:web);XCTFail("Settings save action unreachable");return }
        save.tap()
        // saveSettingsConfirmed only closes the sheet after the actual Swift
        // bridge acknowledges successful archive persistence.
        let confirmed = XCTNSPredicateExpectation(predicate:NSPredicate { _,_ in
            !save.exists && settings.isHittable
        },object:nil)
        guard XCTWaiter.wait(for:[confirmed],timeout:15) == .completed else {
            captureTree("native-archive-save-failed",in:web)
            XCTFail("Settings mutation did not complete");return
        }
        capture("native-archive-after-confirmed-save")
        app.terminate()
        app.launchArguments = [scope] // no seed, and WebKit data store is nonpersistent
        app.launch()
        web = app.webViews.firstMatch
        settings = web.buttons["Impostazioni"]
        guard settings.waitForExistence(timeout:25) else {
            XCTFail("Native archive was not recovered after process relaunch");return
        }
        settings.tap()
        let restored = profileField(in:web)
        guard restored.waitForExistence(timeout:15) else {
            captureTree("native-archive-restored-name-field-missing",in:web)
            XCTFail("Restored profile not accessible");return
        }
        XCTAssertEqual(restored.value as? String,newName,"The confirmed edit must survive termination and reload from the native archive")
        capture("native-archive-restored-name")
    }

    /// Accessibility can get ahead of WKWebView's actual compositor. Check
    /// the captured body pixels as well, excluding native status and tab bars.
    private func bodyHasRenderedContent(_ screenshot:XCUIScreenshot) -> Bool {
        guard let image = screenshot.image.cgImage else { return false }
        let width=CGFloat(image.width),height=CGFloat(image.height)
        let rect=CGRect(x:width*0.04,y:height*0.12,width:width*0.92,height:height*0.69).integral
        guard let body=image.cropping(to:rect) else { return false }
        let side=64
        var pixels=[UInt8](repeating:0,count:side*side*4)
        return pixels.withUnsafeMutableBytes { bytes in
            guard let context=CGContext(data:bytes.baseAddress,width:side,height:side,bitsPerComponent:8,
                bytesPerRow:side*4,space:CGColorSpaceCreateDeviceRGB(),
                bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(body,in:CGRect(x:0,y:0,width:CGFloat(side),height:CGFloat(side)))
            var bright=0
            for i in stride(from:0,to:bytes.count,by:4) {
                if max(bytes[i],max(bytes[i+1],bytes[i+2])) >= 92 { bright += 1 }
            }
            return bright >= 30 // actual dark-mode content, not a uniform dark placeholder
        }
    }

    private func captureRenderedTab(_ title:String,name:String,in app:XCUIApplication) {
        let anchors=["Home":"Registra un pasto","Cibo":"Scatta una foto","Palestra":"Upper / Lower",
                     "Studio":"Inizia focus","Trainer":"Conversazioni"]
        guard let label=anchors[title] else { XCTFail("Unknown tab: "+title);return }
        let web=app.webViews.firstMatch
        let control=web.buttons.matching(NSPredicate(format:"label CONTAINS[c] %@",label)).firstMatch
        var candidate:XCUIScreenshot?
        let ready=XCTNSPredicateExpectation(predicate:NSPredicate { _,_ in
            guard control.exists,control.isHittable else { return false }
            let shot=XCUIScreen.main.screenshot()
            guard self.bodyHasRenderedContent(shot) else { return false }
            candidate=shot
            return true
        },object:nil)
        let outcome=XCTWaiter.wait(for:[ready],timeout:15)
        guard outcome == .completed, let screenshot=candidate else {
            captureTree("tab-content-AX-"+title,in:web)
            capture("FAILED-"+name)
            XCTFail("Tab "+title+" did not present a hittable "+label+" and nonblank composited WebView")
            return
        }
        // Attach the specific screenshot that satisfied both gates, not a new
        // frame that could have become blank during a subsequent transition.
        let attachment=XCTAttachment(screenshot:screenshot)
        attachment.name=name;attachment.lifetime = .keepAlways; add(attachment)
    }

    func testSystemTabBarNavigation() {
        let app = XCUIApplication()
        app.launchArguments = ["--forge-ui-qa"]
        app.launch()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 25))
        XCTAssertTrue(button("Home", in: app).waitForExistence(timeout: 20))
        captureRenderedTab("Home",name:"01-system-home",in:app)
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
            captureRenderedTab(title,name:"02-"+title,in:app)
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
