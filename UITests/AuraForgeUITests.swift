import XCTest
final class AuraForgeUITests:XCTestCase {
    private func skipIfNeeded(_ app:XCUIApplication){
        let button=app.buttons["onboard.skip"]
        if button.waitForExistence(timeout:4){button.tap()}
    }
    func testOnboardingAndSettings(){
        let app=XCUIApplication();app.launchEnvironment["FORGE_UI_TEST"]="1";app.launch()
        XCTAssertTrue(app.buttons["onboard.next"].waitForExistence(timeout:10))
        app.buttons["Palestra"].tap()
        app.buttons["onboard.next"].tap()
        XCTAssertTrue(app.textFields["Energia · kcal"].waitForExistence(timeout:4))
        let slider=app.sliders["target.calories.slider"]
        XCTAssertTrue(slider.waitForExistence(timeout:5))
        let protein=app.textFields["Proteine · g"]
        XCTAssertTrue(protein.waitForExistence(timeout:5))
        let before=protein.value as? String
        slider.adjust(toNormalizedSliderPosition:0.6)
        XCTAssertNotEqual(protein.value as? String,before)
        XCTAssertTrue(app.staticTexts["target.macroEnergy"].exists)
        app.buttons["onboard.next"].tap()
        XCTAssertTrue(app.staticTexts["Il tuo allenamento."].waitForExistence(timeout:4))
        let weightLoss=app.buttons["Dimagrimento"]
        XCTAssertTrue(weightLoss.waitForExistence(timeout:5));weightLoss.tap()
        let legs=app.buttons["onboard.routine.Legs"]
        XCTAssertTrue(legs.waitForExistence(timeout:5));legs.tap()
        app.buttons["onboard.next"].tap()
        XCTAssertTrue(app.staticTexts["Pronto a partire."].waitForExistence(timeout:4))
        app.buttons["onboard.next"].tap()
        XCTAssertTrue(app.buttons["tab.Palestra"].waitForExistence(timeout:10))
        XCTAssertTrue(app.buttons["routine.Legs"].waitForExistence(timeout:5))
        app.buttons["tab.Profilo"].tap()
        app.buttons.containing(.staticText,identifier:"Configurazione").firstMatch.tap()
        XCTAssertTrue(app.buttons["onboard.next"].waitForExistence(timeout:5))
        app.buttons["Chiudi"].firstMatch.tap()
        XCTAssertTrue(app.buttons["tab.Profilo"].waitForExistence(timeout:5))
    }
    func testNativeTabsAndWorkout() {
        let app=XCUIApplication();app.launchEnvironment["FORGE_UI_TEST"]="1";app.launch();skipIfNeeded(app)
        XCTAssertTrue(app.buttons["tab.Oggi"].firstMatch.waitForExistence(timeout:10))
        XCTAssertTrue(app.buttons["home.energy"].waitForExistence(timeout:5))
        XCTAssertTrue(app.buttons["home.training"].exists)
        XCTAssertTrue(app.buttons["home.balance"].exists)
        for title in ["Soldi","Palestra","Pasti","Profilo","Oggi"]{let tab=app.buttons["tab."+title].firstMatch;XCTAssertTrue(tab.waitForExistence(timeout:4));tab.tap();XCTAssertTrue(app.buttons["tab."+title].firstMatch.waitForExistence(timeout:4))}
        app.buttons["tab.Palestra"].firstMatch.tap();let start=app.buttons["workout.start"].firstMatch;XCTAssertTrue(start.waitForExistence(timeout:5));start.tap();if !app.buttons["Registra serie"].isHittable{app.swipeUp()};XCTAssertTrue(app.buttons["Registra serie"].waitForExistence(timeout:5))
        app.buttons["Registra serie"].tap();XCTAssertTrue(app.staticTexts["workout.summary"].waitForExistence(timeout:5));XCTAssertTrue(app.staticTexts["workout.summary"].label.contains("10 rip."));if !app.buttons["workout.alternative"].isHittable{app.swipeDown()};app.buttons["workout.alternative"].tap();XCTAssertTrue(app.buttons["Piegamenti"].waitForExistence(timeout:5));app.buttons["Piegamenti"].tap();XCTAssertTrue(app.staticTexts["Piegamenti"].waitForExistence(timeout:5));XCTAssertTrue(app.staticTexts["workout.summary"].label.contains("10 rip."));let finish=app.buttons["Termina sessione"];if !finish.isHittable{app.swipeUp()};XCTAssertTrue(finish.waitForExistence(timeout:5));finish.tap();XCTAssertTrue(app.buttons["workout.start"].firstMatch.waitForExistence(timeout:5))
    }
    func testRemainingCaloriesHomeAndMeals() {
        let app=XCUIApplication();app.launchEnvironment["FORGE_UI_TEST"]="1";app.launch();skipIfNeeded(app)
        let home=app.buttons["home.energy"]
        XCTAssertTrue(home.waitForExistence(timeout:8))
        XCTAssertEqual(home.label,"Calorie rimanenti")
        let remaining=home.value as? String
        XCTAssertNotNil(remaining)
        XCTAssertTrue((remaining ?? "").contains("kcal"))
        let homeBalance=app.buttons["home.balance"]
        XCTAssertTrue(homeBalance.exists)
        XCTAssertLessThan(homeBalance.frame.maxY,app.buttons["tab.Oggi"].frame.minY)
        app.buttons["tab.Pasti"].tap()
        let meal=app.descendants(matching:.any)["energy.remaining"].firstMatch
        XCTAssertTrue(meal.waitForExistence(timeout:5))
        XCTAssertEqual(meal.value as? String,remaining)
        XCTAssertTrue(app.descendants(matching:.any)["energy.consumed"].firstMatch.exists)
    }
    func testNativeMealEditor() {
        let app=XCUIApplication();app.launchEnvironment["FORGE_UI_TEST"]="1";app.launch();skipIfNeeded(app);app.buttons["tab.Pasti"].firstMatch.tap()
        app.buttons["meal.add"].firstMatch.tap();XCTAssertTrue(app.buttons["Inserimento manuale"].waitForExistence(timeout:5));app.buttons["Inserimento manuale"].tap();XCTAssertTrue(app.textFields["Nome"].waitForExistence(timeout:5));app.textFields["Nome"].tap();app.textFields["Nome"].typeText("Test pasto");app.buttons["Salva"].tap();XCTAssertTrue(app.staticTexts["Test pasto"].waitForExistence(timeout:5))
    }
    func testRecipeEntryOffline() {
        let app=XCUIApplication();app.launchEnvironment["FORGE_UI_TEST"]="1";app.launch();skipIfNeeded(app)
        app.buttons["tab.Pasti"].firstMatch.tap()
        let entry=app.buttons["meal.recipe"].firstMatch
        if !entry.isHittable{app.swipeUp()}
        XCTAssertTrue(entry.waitForExistence(timeout:5));entry.tap()
        let input=app.descendants(matching:.any)["recipe.ingredients"].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout:5))
        let more=app.buttons["Più porzioni"]
        if !more.isHittable{app.swipeUp()};XCTAssertTrue(more.waitForExistence(timeout:5));more.tap()
        XCTAssertEqual(app.staticTexts["recipe.servings"].label,"3")
        let oven=app.buttons["recipe.appliance.Forno"];if !oven.isHittable{app.swipeDown()};XCTAssertTrue(oven.waitForExistence(timeout:5));oven.tap()
        XCTAssertTrue(app.buttons["recipe.generate"].exists)
        XCTAssertFalse(app.buttons["recipe.generate"].isEnabled)
        // No network access or live provider credentials in this simulator test.
        app.buttons["Chiudi"].firstMatch.tap()
        XCTAssertTrue(app.buttons["tab.Pasti"].waitForExistence(timeout:5))
    }
    func testBusinessIdeaEntryOffline() {
        let app=XCUIApplication();app.launchEnvironment["FORGE_UI_TEST"]="1";app.launch();skipIfNeeded(app)
        app.buttons["tab.Soldi"].firstMatch.tap()
        let entry=app.buttons["money.businessIdeas"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout:5));entry.tap()
        let input=app.textFields["business.link"].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout:5))
        XCTAssertTrue(app.descendants(matching:.any)["business.openTikTokio"].firstMatch.exists)
        XCTAssertTrue(app.buttons["business.importFile"].exists)
        XCTAssertTrue(app.buttons["business.importPhotos"].exists)
        XCTAssertTrue(app.buttons["business.analyze"].exists)
        let submit=app.buttons["business.analyze"].firstMatch
        XCTAssertTrue(submit.exists)
        XCTAssertFalse(submit.isEnabled)
        let archive=app.segmentedControls["business.section"].buttons["Archivio"]
        XCTAssertTrue(archive.waitForExistence(timeout:5));archive.tap()
        XCTAssertTrue(app.staticTexts["Nessuna valutazione salvata"].waitForExistence(timeout:5))
        app.buttons["Chiudi"].firstMatch.tap()
        XCTAssertTrue(app.buttons["tab.Soldi"].waitForExistence(timeout:5))
    }
    func testNativeNewFeaturesEntryPoints() {
        let app=XCUIApplication();app.launchEnvironment["FORGE_UI_TEST"]="1";app.launch();skipIfNeeded(app)
        app.buttons["tab.Pasti"].tap();let photo=app.buttons["meal.photo"].firstMatch;XCTAssertTrue(photo.waitForExistence(timeout:5));photo.tap();XCTAssertTrue(app.buttons.containing(.staticText,identifier:"Scegli una foto").firstMatch.waitForExistence(timeout:5));XCTAssertTrue(app.buttons["Chiudi"].firstMatch.exists);app.buttons["Chiudi"].firstMatch.tap()
        app.buttons["tab.Palestra"].tap();let edit=app.buttons.containing(.staticText,identifier:"Personalizza").firstMatch;XCTAssertTrue(edit.waitForExistence(timeout:5));edit.tap();XCTAssertTrue(app.buttons["Nuova scheda"].firstMatch.waitForExistence(timeout:5));app.buttons["Chiudi"].firstMatch.tap()
        app.buttons["tab.Profilo"].tap();let updates=app.buttons.containing(.staticText,identifier:"Aggiornamenti").firstMatch;if !updates.isHittable{app.swipeUp()};XCTAssertTrue(updates.waitForExistence(timeout:5));updates.tap();XCTAssertTrue(app.staticTexts["updates.status"].waitForExistence(timeout:5))
    }

    func testNativeRuntimeUpdateChangesHomeAndRecipe() {
        let app=XCUIApplication();app.launchEnvironment["FORGE_UI_TEST"]="1";app.launchEnvironment["FORGE_UI_UPDATE"]="1";app.launch();skipIfNeeded(app)
        XCTAssertTrue(app.buttons["Scatta pasto"].waitForExistence(timeout:8))
        app.buttons["home.updates"].tap()
        let install=app.buttons["Installa aggiornamento"]
        if !install.isHittable{app.swipeUp()}
        XCTAssertTrue(install.waitForExistence(timeout:8));install.tap()
        let confirm=app.buttons["Installa"]
        XCTAssertTrue(confirm.waitForExistence(timeout:5));confirm.tap()
        let status = app.staticTexts["updates.status"]
        let installed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS[c] %@", "installato"), object: status)
        XCTAssertEqual(XCTWaiter.wait(for: [installed], timeout: 15), .completed, "L’aggiornamento non ha raggiunto lo stato installato")
        app.buttons["Chiudi"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Foto pasto"].waitForExistence(timeout:5))
        XCTAssertFalse(app.buttons["Scatta pasto"].exists)
        XCTAssertTrue(app.buttons["home.energy"].exists)
        app.buttons["tab.Pasti"].tap()
        let recipe=app.buttons["meal.recipe"].firstMatch
        if !recipe.isHittable{app.swipeUp()}
        XCTAssertTrue(recipe.waitForExistence(timeout:5));recipe.tap()
        let servings=app.staticTexts["recipe.servings"]
        if !servings.isHittable{app.swipeUp()}
        XCTAssertTrue(servings.waitForExistence(timeout:5));XCTAssertEqual(servings.label,"3")
        app.buttons["Chiudi"].firstMatch.tap()
        app.buttons["tab.Profilo"].tap()
        let tools=app.buttons.containing(.staticText,identifier:"Strumenti").firstMatch
        XCTAssertTrue(tools.waitForExistence(timeout:5));tools.tap()
        let newPage=app.buttons.containing(.staticText,identifier:"Calcolo test").firstMatch
        XCTAssertTrue(newPage.waitForExistence(timeout:5));newPage.tap()
        XCTAssertTrue(app.staticTexts["200 kcal"].waitForExistence(timeout:5))
    }
}
