import XCTest

final class FeedScrollTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testLandingMenuOpensOnlyFromLeftEdge() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-appLanguage", "en"]
        app.launch()
        let close = app.buttons["Close menu"]
        let centre = app.coordinate(withNormalizedOffset: .init(dx: 0.4, dy: 0.35))
        let edge = app.coordinate(withNormalizedOffset: .init(dx: 0.02, dy: 0.35))
        let end = app.coordinate(withNormalizedOffset: .init(dx: 0.75, dy: 0.35))
        centre.press(forDuration: 0.05, thenDragTo: end)
        XCTAssertFalse(close.exists)
        edge.press(forDuration: 0.05, thenDragTo: end)
        XCTAssertTrue(close.waitForExistence(timeout: 3))
    }

    @MainActor
    func testFeedMenuButtonStaysAtTheUpperLeft() {
        let app = openSecondFable()
        let button = app.buttons["Menu"]
        XCTAssertTrue(button.waitForExistence(timeout: 3))
        XCTAssertLessThan(button.frame.midX, app.frame.width * 0.25)
        XCTAssertLessThan(button.frame.midY, app.frame.height * 0.2)
    }

    @MainActor
    func testResumingSecondFableDoesNotAwardAReadBadge() {
        let app = openSecondFable()
        app.buttons["Menu"].tap()
        app.buttons["About"].tap()
        let progress = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ AND label ENDSWITH %@", "0 of ", " fables read")).firstMatch
        XCTAssertTrue(progress.waitForExistence(timeout: 3))
    }

    @MainActor
    func testMarkingStoryAtTheEndAwardsOneReadBadge() {
        let app = openSecondFable()
        let scroll = app.scrollViews.containing(.staticText, identifier: "The Boy Who Cried Wolf").firstMatch
        let mark = scroll.buttons["Mark as read"]
        // XCTest can report a clipped control as hittable even below the
        // scroll viewport. Bring the whole control clear of the feed chrome.
        func markIsFullyVisible() -> Bool {
            let viewport = scroll.frame
            let button = mark.frame
            return mark.isHittable && button.minY >= viewport.minY
                && button.maxY < min(viewport.maxY, app.frame.maxY - 80)
        }
        for _ in 0..<14 {
            if markIsFullyVisible() { break }
            drag(in: app, from: 0.75, to: 0.3)
        }
        XCTAssertTrue(markIsFullyVisible())
        assertPage(2, in: app)
        mark.tap()
        XCTAssertTrue(scroll.buttons["Marked as read"].waitForExistence(timeout: 3))
        app.buttons["Menu"].tap()
        app.buttons["About"].tap()
        let progress = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ AND label ENDSWITH %@", "1 of ", " fables read")).firstMatch
        XCTAssertTrue(progress.waitForExistence(timeout: 3))
    }

    @MainActor
    func testBottomEdgeCannotOpenStudyForAnAdjacentFable() {
        let app = openSecondFable()
        let adjacentTitle = "The Tortoise and the Hare"
        // The old synthetic tap around the home indicator landed on the
        // still-visible top of the NEXT card and opened its study sheet.
        let adjacent = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", adjacentTitle)).firstMatch
        XCTAssertFalse(adjacent.exists, "Off-page content must not be exposed to accessibility")

        app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.965)).tap()
        assertPage(2, in: app, "A tap at the bottom must not open or turn to the next fable")
    }

    @MainActor
    func testAdjacentFableLeavesAccessibilityAfterPaging() {
        let app = openSecondFable()
        let wolf = "The Boy Who Cried Wolf"
        let tortoise = "The Tortoise and the Hare"

        // Paging forward: drags scroll; once the page is at its bottom the
        // next drag turns it. The neighbour must leave the accessibility
        // tree both after paging TO it and after paging BACK.
        var turned = false
        for _ in 0..<14 {
            drag(in: app, from: 0.79, to: 0.24)
            let page3 = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label == %@", "Fable 3 of 10")).firstMatch
            if page3.exists { turned = true; break }
        }
        XCTAssertTrue(turned, "Expected the swipe to reach the adjacent fable")
        XCTAssertTrue(app.staticTexts[tortoise].waitForExistence(timeout: 2),
                      "The active fable must remain accessible")
        XCTAssertFalse(app.staticTexts[wolf].exists,
                       "The previous fable must leave the accessibility tree after paging")

        drag(in: app, from: 0.24, to: 0.79)
        assertPage(2, in: app)
        XCTAssertTrue(app.staticTexts[wolf].waitForExistence(timeout: 2),
                      "The reopened fable must be accessible again")
        XCTAssertFalse(app.staticTexts[tortoise].exists,
                       "The next fable must leave the accessibility tree after paging back")
    }

    @MainActor
    func testReturningToTopDoesNotTurnThePageUntilTheNextSwipe() {
        let app = openSecondFable()
        let title = app.staticTexts["The Boy Who Cried Wolf"]
        XCTAssertTrue(title.isHittable)
        let topY = title.frame.midY

        drag(in: app, from: 0.71, to: 0.44)
        assertPage(2, in: app)
        XCTAssertLessThan(title.frame.midY, topY - 50, "The story must be scrolled before swiping back")

        drag(in: app, from: 0.28, to: 0.84)
        assertPage(2, in: app)
        XCTAssertTrue(title.isHittable)
        XCTAssertEqual(title.frame.midY, topY, accuracy: 5, "The swipe should return the text to its top")

        drag(in: app, from: 0.28, to: 0.84)
        assertPage(1, in: app)
    }

    @MainActor
    func testNextPageRequiresAnotherSwipeAfterReachingTheBottom() {
        let app = openSecondFable()
        let scroll = app.scrollViews.containing(.staticText, identifier: "The Boy Who Cried Wolf").firstMatch
        let readAloud = scroll.buttons["Read this fable aloud"]
        var reachedBottom = false
        for _ in 0..<10 {
            drag(in: app, from: 0.79, to: 0.24)
            assertPage(2, in: app)
            // The final button sits above 90 points of bottom padding.
            // Check its position rather than hit testing through feed controls.
            if readAloud.exists, readAloud.frame.minY >= scroll.frame.minY,
               scroll.frame.maxY - readAloud.frame.maxY >= 89 {
                reachedBottom = true
                break
            }
        }
        XCTAssertTrue(reachedBottom, "Expected the swipe to reach the bottom without turning the page")
        drag(in: app, from: 0.72, to: 0.23)
        assertPage(3, in: app)
    }

    @MainActor
    func testTappingTheFableStillOpensTheStudySheet() {
        let app = openSecondFable()
        app.staticTexts["The Boy Who Cried Wolf"].tap()
        XCTAssertTrue(app.staticTexts["The moral, explained"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func openSecondFable() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-lastFableID", "boy-wolf", "-AppleLanguages", "(en)", "-appLanguage", "en", "-readFableIDs", "()", "--disable-cloud-fables-for-testing"]
        app.launch()
        let resume = app.buttons["Continue reading"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        resume.tap()
        assertPage(2, in: app)
        return app
    }

    @MainActor
    private func assertPage(_ index: Int, in app: XCUIApplication, _ message: String? = nil,
                            file: StaticString = #filePath, line: UInt = #line) {
        let page = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Fable \(index) of 10")).firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 2), message ?? "Expected fable \(index)", file: file, line: line)
    }

    @MainActor
    private func drag(in app: XCUIApplication, from start: CGFloat, to end: CGFloat) {
        let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: start))
        let destination = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: end))
        origin.press(forDuration: 0.05, thenDragTo: destination, withVelocity: .slow, thenHoldForDuration: 0.25)
    }
}
