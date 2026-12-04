import XCTest

@MainActor
final class AuditLocalisationTests: XCTestCase {
    func testEnglishLandingAndStudyUseReadableLabels() {
        let app = launch(language: "en")
        let start = app.buttons["Start from the beginning"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.tap()
        let study = app.staticTexts["The Fox and the Grapes"]
        XCTAssertTrue(study.waitForExistence(timeout: 8))
        study.tap()
        XCTAssertTrue(app.staticTexts["The moral, explained"].waitForExistence(timeout: 8))
    }

    func testGermanLandingAndLibraryUseLocalisedLabels() {
        let app = launch(language: "de")
        XCTAssertTrue(app.buttons["Von vorn beginnen"].waitForExistence(timeout: 8))
        let library = app.buttons["Alle Fabeln"]
        XCTAssertTrue(library.waitForExistence(timeout: 8))
        library.tap()
        XCTAssertTrue(app.buttons["Fertig"].waitForExistence(timeout: 8))
    }

    func testLegacyArabicStoryIDStillOffersContinueInEnglish() {
        let app = launch(language: "en", lastFableID: "row-pitcher")
        let resume = app.buttons["Continue reading"]
        XCTAssertTrue(resume.waitForExistence(timeout: 8))
        resume.tap()
        XCTAssertTrue(app.staticTexts["The Crow and the Pitcher"].waitForExistence(timeout: 8))
    }

    func testDrawerRestoreRequiresParentGateAndCanBeCancelled() {
        let app = launch(language: "en")
        app.buttons["Menu"].tap()
        let restore = app.buttons["Restore purchases"]
        if !restore.isHittable { app.scrollViews.containing(.button, identifier: "Restore purchases").firstMatch.swipeUp() }
        restore.tap()
        XCTAssertTrue(app.staticTexts["For grown-ups"].waitForExistence(timeout: 5))
        app.buttons["parentGateCancel"].tap()
        XCTAssertTrue(app.buttons["Menu"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    func testFirstReminderEnableRequiresParentGate() {
        let app = launch(language: "en")
        app.buttons["Menu"].tap()
        app.buttons["Bedtime"].tap()
        let reminder = app.switches["Remind me daily"]
        XCTAssertTrue(reminder.waitForExistence(timeout: 5))
        if !reminder.isHittable { app.scrollViews.firstMatch.swipeUp() }
        reminder.tap()
        XCTAssertTrue(app.staticTexts["For grown-ups"].waitForExistence(timeout: 5))
        app.buttons["parentGateCancel"].tap()
        XCTAssertEqual(reminder.value as? String, "0")
    }

    func testNumberCodeRejectsWrongAnswerThenOpensPaywall() {
        let app = launch(language: "en")
        app.buttons["Menu"].tap()
        app.buttons["Go Premium"].tap()
        let numberCode = app.buttons["Use a number code"]
        XCTAssertTrue(numberCode.waitForExistence(timeout: 5))
        numberCode.tap()
        let prompt = app.staticTexts["parentGatePrompt"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        let prefix = "Enter these four digits: "
        XCTAssertTrue(prompt.label.hasPrefix(prefix))
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.numberStyle = .spellOut
        guard let answer = formatter.number(from: String(prompt.label.dropFirst(prefix.count)))?.stringValue else {
            return XCTFail("The challenge must provide a readable number")
        }
        let input = app.textFields["4-digit code"]
        input.tap()
        input.typeText("0000")
        app.buttons["Verify code"].tap()
        XCTAssertTrue(app.staticTexts["That code is incorrect. Try again."].waitForExistence(timeout: 5))
        input.tap()
        input.typeText(answer)
        app.buttons["Verify code"].tap()
        XCTAssertTrue(app.buttons["Restore purchases"].waitForExistence(timeout: 5))
        XCTAssertFalse(prompt.exists)
    }

    private func launch(language: String, lastFableID: String = "") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-appLanguage", language, "-lastFableID", lastFableID,
                               "-bedtimeReminderEnabled", "NO", "--disable-cloud-fables-for-testing"]
        app.launch()
        return app
    }
}
