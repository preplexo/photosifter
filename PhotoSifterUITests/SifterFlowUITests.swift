import XCTest

final class SifterFlowUITests: PhotoSifterUITestCase {

    // MARK: - Helpers

    private var photoCard: XCUIElement {
        app.descendants(matching: .any)["photoCard"].firstMatch
    }

    /// Navigate to the first available sifter session, or skip if none.
    private func openFirstSifterSession() throws {
        launchAuthorized()

        let menu = app.buttons["menuButton"]
        guard menu.waitForExistence(timeout: 30) else {
            throw XCTSkip("Menu button not found.")
        }
        menu.tap()
        app.buttons["menuItem_memories"].tap()

        let firstRow = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "groupRow_")).firstMatch
        guard firstRow.waitForExistence(timeout: 30) else {
            throw XCTSkip("No photo groups found on this device — run on a simulator with near-duplicate photos.")
        }
        firstRow.tap()

        guard photoCard.waitForExistence(timeout: 5) else {
            throw XCTSkip("Sifter card did not appear.")
        }
    }

    // MARK: - Card appearance

    func testSifterScreen_photoCardAppears() throws {
        try openFirstSifterSession()

        let card = photoCard
        XCTAssertTrue(card.exists)
        XCTAssertTrue(card.isHittable)
    }

    func testSifterScreen_navigationTitleShowsProgress() throws {
        try openFirstSifterSession()

        let navBarPredicate = NSPredicate(format: "label MATCHES '\\\\d+ of \\\\d+'")
        let navTitle = app.navigationBars.staticTexts.matching(navBarPredicate).firstMatch
        XCTAssertTrue(navTitle.waitForExistence(timeout: 3), "Navigation should show '1 of N'")
    }

    // MARK: - Swipe right (keep)

    func testSwipeRight_advancesCard() throws {
        try openFirstSifterSession()

        let card = photoCard
        let initialNavTitle = app.navigationBars.staticTexts.firstMatch.label

        card.swipeRight()

        // Nav title should update
        let newNavPredicate = NSPredicate(format: "label != %@", initialNavTitle)
        let updatedTitle = app.navigationBars.staticTexts.matching(newNavPredicate).firstMatch
        XCTAssertTrue(
            updatedTitle.waitForExistence(timeout: 3),
            "Navigation title should update after swipe"
        )
    }

    // MARK: - Swipe left (delete)

    func testSwipeLeft_advancesCard() throws {
        try openFirstSifterSession()

        let card = photoCard
        let initialNavTitle = app.navigationBars.staticTexts.firstMatch.label

        card.swipeLeft()

        let newNavPredicate = NSPredicate(format: "label != %@", initialNavTitle)
        let updatedTitle = app.navigationBars.staticTexts.matching(newNavPredicate).firstMatch
        XCTAssertTrue(updatedTitle.waitForExistence(timeout: 3))
    }

    // MARK: - Complete a full group

    func testCompletingAllSwipes_showsBatchDoneScreen() throws {
        app.launchArguments = ["UI_TESTING", "SMALL_GROUP"]  // hint to use a 2-photo group
        app.launch()

        let firstRow = app.cells.firstMatch
        guard firstRow.waitForExistence(timeout: 30) else {
            throw XCTSkip("No groups on this device.")
        }
        firstRow.tap()

        let card = photoCard
        guard card.waitForExistence(timeout: 5) else {
            throw XCTSkip("Card did not appear.")
        }

        // Swipe through all cards
        var swiped = 0
        while photoCard.exists && swiped < 50 {
            photoCard.swipeRight()
            swiped += 1
            // Small delay for animation
            _ = photoCard.waitForExistence(timeout: 1)
        }

        // Summary sheet should appear
        let continueSifting = app.buttons["continueSiftingButton"]
        XCTAssertTrue(
            continueSifting.waitForExistence(timeout: 5),
            "Session summary with 'Continue Sifting' button should appear after completing all swipes"
        )
    }

    // MARK: - Summary screen

    func testSummaryScreen_continueButton_dismissesSheet() throws {
        app.launchArguments = ["UI_TESTING", "SMALL_GROUP"]
        app.launch()

        let firstRow = app.cells.firstMatch
        guard firstRow.waitForExistence(timeout: 30) else { throw XCTSkip("No groups.") }
        firstRow.tap()

        let card = photoCard
        guard card.waitForExistence(timeout: 5) else { throw XCTSkip("Card did not appear.") }

        var swiped = 0
        while photoCard.exists && swiped < 50 {
            photoCard.swipeRight()
            swiped += 1
            _ = photoCard.waitForExistence(timeout: 1)
        }

        let continueButton = app.buttons["continueSiftingButton"]
        guard continueButton.waitForExistence(timeout: 5) else { throw XCTSkip("Summary not shown.") }

        continueButton.tap()

        // Should return to sifter or library
        let sifterOrLibrary = app.navigationBars.firstMatch
        XCTAssertTrue(sifterOrLibrary.waitForExistence(timeout: 3))
    }

    // MARK: - Leaving the sifter

    /// There is no back button: the side menu is the way out of a pushed page.
    func testSideMenu_leavesSifterForFlick() throws {
        try openFirstSifterSession()

        XCTAssertFalse(app.buttons["backButton"].exists, "Pages show the burger, not a back button")
        app.buttons["menuButton"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["sideMenu"].firstMatch.waitForExistence(timeout: 3),
                      "Burger should open the side menu")

        app.buttons["menuItem_flick"].tap()

        XCTAssertTrue(app.buttons["menuButton"].waitForExistence(timeout: 3),
                      "Should land on Flick with the burger in place")
        let closed = expectation(for: NSPredicate(format: "hittable == false"),
                                 evaluatedWith: app.descendants(matching: .any)["sideMenu"].firstMatch)
        wait(for: [closed], timeout: 3)
    }

    // MARK: - Strip taps

    func testPhotoStrip_tapOnMiddleThumbnail_jumpsToIt() throws {
        launchAuthorized()
        let card = app.descendants(matching: .any)["photoCard"].firstMatch
        guard card.waitForExistence(timeout: 60) else {
            throw XCTSkip("Flick card did not appear.")
        }
        try tapStripItemAndExpectJump(index: StripTap.middleIndex)
    }

    func testVideoStrip_tapOnMiddleThumbnail_jumpsToIt() throws {
        launchAuthorized()
        let menu = app.buttons["menuButton"]
        guard menu.waitForExistence(timeout: 30) else {
            throw XCTSkip("Menu button not found.")
        }
        menu.tap()
        let videos = app.buttons["menuItem_videos"]
        guard videos.waitForExistence(timeout: 5) else {
            throw XCTSkip("Videos menu item not found.")
        }
        videos.tap()
        try tapStripItemAndExpectJump(index: StripTap.middleIndex)
    }

    private enum StripTap {
        static let identifierPrefix = "stripItem_"
        static let middleIndex = 1
    }

    private func tapStripItemAndExpectJump(index: Int) throws {
        let item = app.descendants(matching: .any)["\(StripTap.identifierPrefix)\(index)"].firstMatch
        guard item.waitForExistence(timeout: 30) else {
            throw XCTSkip("The strip has fewer than \(index + 1) items.")
        }
        item.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let expected = NSPredicate(format: "label BEGINSWITH %@", "\(index + 1) of ")
        let title = app.navigationBars.descendants(matching: .any).matching(expected).firstMatch
        XCTAssertTrue(
            title.waitForExistence(timeout: 3),
            "Tapping strip item \(index) should make it the current card"
        )
    }

    // MARK: - Quick Win mode buttons

    func testQuickWinScreenshots_deleteAllButtonReplacesKeepOnly() throws {
        app.launchArguments = ["UI_TESTING", "QUICK_WIN_SCREENSHOTS"]
        app.launch()

        let firstRow = app.cells.firstMatch
        guard firstRow.waitForExistence(timeout: 30) else {
            throw XCTSkip("No photo groups on this device.")
        }

        // Tap the Screenshots pill if visible; otherwise open any group
        let screenshotsPill = app.buttons["Screenshots"]
        if screenshotsPill.waitForExistence(timeout: 5) {
            screenshotsPill.tap()
        } else {
            throw XCTSkip("No screenshots found on this simulator — skipping Quick Win UI test.")
        }

        let card = photoCard
        guard card.waitForExistence(timeout: 5) else {
            throw XCTSkip("Sifter card did not appear.")
        }

        XCTAssertTrue(app.buttons["deleteAllButton"].exists,   "Delete All button should be present in screenshots mode")
        XCTAssertFalse(app.buttons["keepOnlyButton"].exists,   "Keep Only button must not appear in screenshots mode")
    }

    func testQuickWinDuplicates_keepOldestButtonReplacesKeepOnly() throws {
        app.launchArguments = ["UI_TESTING"]
        app.launch()

        let firstRow = app.cells.firstMatch
        guard firstRow.waitForExistence(timeout: 30) else {
            throw XCTSkip("No photo groups on this device.")
        }

        let duplicatesPill = app.buttons["Exact Duplicates"]
        if duplicatesPill.waitForExistence(timeout: 5) {
            duplicatesPill.tap()
        } else {
            throw XCTSkip("No exact duplicates found on this simulator — skipping Quick Win UI test.")
        }

        let card = photoCard
        guard card.waitForExistence(timeout: 5) else {
            throw XCTSkip("Sifter card did not appear.")
        }

        XCTAssertTrue(app.buttons["keepOldestButton"].exists,  "Keep Oldest button should be present in duplicates mode")
        XCTAssertFalse(app.buttons["keepOnlyButton"].exists,   "Keep Only button must not appear in duplicates mode")
    }
}
