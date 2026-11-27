import XCTest
final class AuraForgeUITests: XCTestCase {
    func testNativeCrystalAndCoach() throws {
        let app=XCUIApplication()
        app.launchArguments=["--forge-ui-qa"]
        app.launch()
        let home=app.buttons["dock.home"]
        XCTAssertTrue(home.waitForExistence(timeout:30))
        let actor=app.otherElements["forge.native.coach"]
        let anyActor=app.descendants(matching:.any)["forge.native.coach"].firstMatch
        XCTAssertTrue(anyActor.waitForExistence(timeout:15),"Native mascot missing")
        let initial=anyActor.value as? String ?? ""
        let progression=XCTNSPredicateExpectation(predicate:NSPredicate(format:"value != %@",initial),object:anyActor)
        XCTAssertEqual(XCTWaiter.wait(for:[progression],timeout:6),.completed,"No native frame updates")
        let changed=anyActor.value as? String ?? ""
        XCTAssertNotEqual(initial,changed)
        let initialPose=changed.components(separatedBy:"|").first ?? ""
        let nextPose=XCTNSPredicateExpectation(predicate:NSPredicate(format:"NOT (value BEGINSWITH %@)",initialPose+"|"),object:anyActor)
        XCTAssertEqual(XCTWaiter.wait(for:[nextPose],timeout:10),.completed,"Native pose did not rotate")
        let optic=XCTNSPredicateExpectation(predicate:NSPredicate(format:"value CONTAINS %@", "|optics:rendered"),object:home)
        XCTAssertEqual(XCTWaiter.wait(for:[optic],timeout:20),.completed,"No completed Metal frame")
        let image=XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        image.name="Native crystal and native coach";image.lifetime = .keepAlways;add(image)
        print("Native actor: \(anyActor.value ?? "") Native optics: \(home.value ?? "")")
    }
}
