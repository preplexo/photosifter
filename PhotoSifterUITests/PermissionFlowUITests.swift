import XCTest

final class PermissionFlowUITests: PhotoSifterUITestCase {

    // MARK: - Permission screen appearance

    func testPermissionScreen_appearsOnFirstLaunch() {
        launchFresh()

        // The permission screen headline should be visible
        let title = app.staticTexts["FlickPic"]
        XCTAssertTrue(title.waitForExistence(timeout: 5), "App title should appear on the permission screen")
    }

    func testPermissionScreen_showsFeatureBullets() {
        launchFresh()

        let bullets = [
            "Finds similar shots right on your iPhone",
            "Deleted photos stay in Recently Deleted for 30 days",
        ]
        for text in bullets {
            XCTAssertTrue(
                app.staticTexts[text].waitForExistence(timeout: 3),
                "Feature bullet '\(text)' should be visible"
            )
        }
    }

    func testPermissionScreen_allowButton_exists() {
        launchFresh()

        let button = app.buttons["allowPhotoAccessButton"]
        XCTAssertTrue(button.waitForExistence(timeout: 5), "Allow Photo Access button should exist")
        XCTAssertTrue(button.isEnabled)
    }

    func testPermissionScreen_allowButton_tappable() {
        launchFresh()

        let button = app.buttons["allowPhotoAccessButton"]
        XCTAssertTrue(button.waitForExistence(timeout: 5))

        // Tapping triggers the system permission dialog — we can't assert past that in UI tests
        // without special entitlements. Just verify the button responds.
        XCTAssertTrue(button.isHittable)
    }

    // MARK: - Denied state

    func testDeniedView_showsSettingsButton() {
        app.launchArguments = ["UI_TESTING", "FORCE_DENIED"]
        app.launch()

        let settingsButton = app.buttons["Open Settings"]
        XCTAssertTrue(settingsButton.waitForExistence(timeout: 5), "Open Settings button should appear when access is denied")
    }
}
