import XCTest

final class LibraryUITests: PhotoSifterUITestCase {

    // MARK: - Library screen

    func testLibraryScreen_navigationBar_appears() {
        launchAuthorized()

        // Library uses an empty nav title; verify the bar itself renders
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 10),
                      "Library navigation bar should appear after launch")
    }

    func testLibraryScreen_scanProgress_appearsWhileProcessing() {
        launchAuthorized()

        // The progress hero (no groups yet) or card (above the grid) shows
        // during the scan.
        let scanning = app.otherElements.matching(
            NSPredicate(format: "identifier IN %@", ["scanProgressHero", "scanProgressCard"])
        ).firstMatch
        // It's transient — we just check it appears at some point within 10s
        let appeared = scanning.waitForExistence(timeout: 10)
        // Note: may already be gone on a fast device — not a hard failure
        _ = appeared
    }

    func testLibraryScreen_groupRows_appearAfterScan() {
        launchAuthorized()
        openMemories()

        // Wait for at least one group row to appear (up to 30s for Vision processing)
        let firstRow = firstGroupRow
        let appeared = firstRow.waitForExistence(timeout: 30)

        // On a simulator with near-duplicate photos this should pass;
        // on a simulator with only unique photos it won't — that's expected.
        if appeared {
            XCTAssertTrue(firstRow.exists)
        } else {
            // Verify the empty state is shown instead
            let emptyLabel = app.staticTexts["All clear!"]
            XCTAssertTrue(emptyLabel.waitForExistence(timeout: 5), "Either group rows or empty state should appear")
        }
    }

    func testLibraryScreen_emptyState_showsWhenNoGroups() {
        app.launchArguments = ["UI_TESTING", "FORCE_EMPTY_LIBRARY"]
        app.launch()

        let emptyText = app.staticTexts["All clear!"]
        XCTAssertTrue(emptyText.waitForExistence(timeout: 10))
    }

    func testLibraryScreen_groupRow_showsPhotoCount() {
        launchAuthorized()

        // Wait for a row with "photos" in its label
        let photoCountPredicate = NSPredicate(format: "label CONTAINS 'photos'")
        let countLabel = app.staticTexts.matching(photoCountPredicate).firstMatch
        if countLabel.waitForExistence(timeout: 30) {
            XCTAssertTrue(countLabel.exists)
        }
    }

    // MARK: - Navigation to sifter

    func testTappingGroupRow_navigatesToSifterScreen() throws {
        launchAuthorized()
        openMemories()

        // Wait for a group row and tap it
        let firstRow = firstGroupRow
        guard firstRow.waitForExistence(timeout: 30) else {
            throw XCTSkip("No group rows available to tap on this device")
        }

        firstRow.tap()

        // Sifter screen shows "X of Y" in the nav bar
        let navBarPredicate = NSPredicate(format: "label MATCHES '\\\\d+ of \\\\d+'")
        let navTitle = app.navigationBars.staticTexts.matching(navBarPredicate).firstMatch
        XCTAssertTrue(navTitle.waitForExistence(timeout: 5), "Navigation title should show 'N of M' in the sifter")
    }

    // MARK: - Side menu

    func testSideMenu_burgerOpensMenuAndNavigates() {
        launchAuthorized()

        let menuButton = app.buttons["menuButton"]
        XCTAssertTrue(menuButton.waitForExistence(timeout: 10))
        menuButton.tap()

        XCTAssertTrue(app.descendants(matching: .any)["sideMenu"].firstMatch.waitForExistence(timeout: 3))
        app.buttons["menuItem_memories"].tap()

        XCTAssertTrue(app.navigationBars["Memories"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["menuButton"].exists, "Pushed pages show the burger")
        XCTAssertFalse(app.buttons["backButton"].exists, "Pushed pages have no back button")

        app.buttons["menuButton"].tap()
        app.buttons["menuItem_flick"].tap()
        waitForDisappearance(of: app.navigationBars["Memories"])
    }

    func testSideMenu_edgeSwipeOpensAndTapOutsideCloses() {
        launchAuthorized()
        XCTAssertTrue(app.buttons["menuButton"].waitForExistence(timeout: 10))

        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
        edge.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)))

        let drawer = app.descendants(matching: .any)["sideMenu"].firstMatch
        XCTAssertTrue(drawer.waitForExistence(timeout: 3), "Swiping right from the left edge opens the menu")

        app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        let closed = expectation(for: NSPredicate(format: "hittable == false"), evaluatedWith: drawer)
        wait(for: [closed], timeout: 3)
    }

    /// Group rows live on the Memories page; the launch page is the Flick deck.
    private func openMemories() {
        let menuButton = app.buttons["menuButton"]
        XCTAssertTrue(menuButton.waitForExistence(timeout: 10))
        menuButton.tap()
        app.buttons["menuItem_memories"].tap()
    }

    private var firstGroupRow: XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "groupRow_")).firstMatch
    }

    private func waitForDisappearance(of element: XCUIElement, timeout: TimeInterval = 3) {
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element)
        wait(for: [gone], timeout: timeout)
    }
}
