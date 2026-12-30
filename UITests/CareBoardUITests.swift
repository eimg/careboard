import XCTest

final class CareBoardUITests: XCTestCase {
    #if DEBUG && targetEnvironment(simulator)
    func testStandaloneVoicePreview() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-msay.direct", "NO"]
        app.launch()
        app.buttons["msay-settings"].tap()
        app.buttons["careboard-voices"].tap()
        let preview = app.buttons["preview-htet-myat"]
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        preview.tap()
        XCTAssertTrue(app.buttons["preview-htet-myat"].label.contains("Stop"))
        preview.tap()
        XCTAssertTrue(preview.label.contains("Preview"))
    }

    func testMSayEyeControl() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-msay.direct", "YES", "-msay.mode", "Assisted Talk",
                               "-msay-test-board", "-msay.eye.choices", "2", "-msay.speak", "NO", "-msay.confirm", "NO"]
        app.launch()
        let eyes = app.buttons["msay-Eye Control"]
        XCTAssertTrue(eyes.waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["msay-Assisted Talk"].exists)
        eyes.tap()
        XCTAssertTrue(app.buttons["msay-eye-practice"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.alerts.firstMatch.exists)
        app.buttons["Dwell"].tap()
        app.buttons["msay-eye-practice"].tap()
        XCTAssertTrue(app.staticTexts["msay-eye-status"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["msay-eye-stop"].exists)
        // Simulator-only touch input drives the actual paged eye board.
        app.buttons["msay-eye-start"].tap()
        func choose(_ index: Int, _ label: String) {
            let tile = app.buttons["msay-eye-tile-\(index)"]
            XCTAssertTrue(tile.waitForExistence(timeout: 4))
            XCTAssertTrue(tile.label.contains(label), tile.label)
            tile.tap()
        }
        choose(2, "Free Talk")
        choose(1, "ရေ")
        choose(1, "ရေသောက်")
        choose(1, "ရေမသောက်ချင်ဘူး")
        let output = app.staticTexts["msay-eye-text"]
        XCTAssertEqual(output.label, "ရေမသောက်ချင်ဘူး")
        choose(0, "ပြောမယ်")
        choose(2, "နောက်သို့")
        choose(2, "CareBoard")
        choose(0, "Yes / No")
        choose(0, "ဟုတ်တယ်")
        XCTAssertEqual(output.label, "ဟုတ်တယ်")
        choose(3, "နောက်ထပ်")
        choose(2, "နောက်သို့")
        choose(2, "CareBoard")
        choose(1, "Quick Talk")
        for _ in 0..<3 { choose(3, "နောက်ထပ်") }
        choose(0, "လိုအပ်တာများ")
        choose(2, "နောက်သို့")
        XCTAssertTrue(app.buttons["msay-eye-tile-0"].label.contains("လိုအပ်တာများ"))
        for _ in 0..<3 { choose(2, "နောက်သို့") }
        choose(2, "CareBoard")
        choose(2, "Free Talk")
        XCTAssertEqual(output.label, "ရေမသောက်ချင်ဘူး")
        app.buttons["msay-eye-stop"].tap()
        app.buttons["msay-use-touch"].tap()
        XCTAssertTrue(app.buttons["msay-draft"].label.contains("ရေမသောက်ချင်ဘူး"))
        app.buttons["msay-use-eyes"].tap()
        let forget = app.buttons["msay-eye-forget"]
        XCTAssertTrue(forget.waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["Dwell"].isSelected)
        app.buttons["msay-exit"].tap()
        XCTAssertTrue(eyes.waitForExistence(timeout: 4))
        eyes.tap()
        XCTAssertTrue(forget.waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["msay-eye-stop"].exists)
        forget.tap()
        XCTAssertFalse(forget.exists)
        app.buttons["msay-exit"].tap()
    }

    func testMSayDensePagesAndSavedCalibration() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        let choices = pad ? 6 : 4
        let next = pad ? 8 : 5
        if pad { XCUIDevice.shared.orientation = .landscapeLeft }
        defer { if pad { XCUIDevice.shared.orientation = .portrait } }
        app.launchArguments = ["-msay.direct", "YES", "-msay.mode", "Eye Control",
                               "-msay-test-board", "-msay.speak", "NO"]
        app.launch()
        let start = app.buttons["msay-eye-start"]
        XCTAssertTrue(start.waitForExistence(timeout: 6))
        app.buttons[String(choices)].tap()
        start.tap()
        func tile(_ index: Int) -> XCUIElement { app.buttons["msay-eye-tile-\(index)"] }
        XCTAssertTrue(tile(1).waitForExistence(timeout: 4))
        tile(1).tap()
        XCTAssertTrue(tile(choices - 1).isHittable)
        XCTAssertTrue(tile(next).isHittable)
        tile(next).tap()
        XCTAssertTrue(tile(6 - choices).label.contains("လိုအပ်တာများ"))
        tile(6 - choices).tap()
        tile(choices).tap()
        XCTAssertTrue(tile(6 - choices).label.contains("လိုအပ်တာများ"))
        tile(choices).tap()
        tile(pad ? 7 : 4).tap()
        XCTAssertTrue(tile(1).label.contains("Quick Talk"))
        app.buttons["msay-eye-stop"].tap()
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["msay-eye-recalibrate"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["msay-eye-stop"].exists)
        app.buttons["8"].tap()
        XCTAssertTrue(app.buttons["8"].isSelected)
        XCTAssertTrue(app.buttons["msay-eye-recalibrate"].exists)
        start.tap()
        XCTAssertTrue(tile(1).waitForExistence(timeout: 4))
        tile(1).tap()
        XCTAssertTrue(tile(7).isHittable)
        XCTAssertTrue(tile(10).isHittable)
        app.buttons["msay-eye-stop"].tap()
        app.buttons["msay-eye-forget"].tap()
        XCTAssertFalse(app.buttons["msay-eye-recalibrate"].exists)
    }

    func testMSayAnswers() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-msay.direct", "YES", "-msay.mode", "Yes / No",
                               "-msay.captions", "YES", "-msay.speak", "NO",
                               "-msay.confirm", "NO", "-msay.large", "NO"]
        app.launch()
        let yes = app.buttons["msay-tile-0"]
        let no = app.buttons["msay-tile-1"]
        XCTAssertTrue(yes.waitForExistence(timeout: 8))
        XCTAssertTrue(yes.label.contains("Yes"))
        let target = CGPoint(x: no.frame.midX, y: no.frame.midY)
        yes.tap()
        let message = app.staticTexts["msay-message"]
        XCTAssertTrue(message.waitForExistence(timeout: 3))
        XCTAssertEqual(message.label, "ဟုတ်တယ်")
        XCTAssertTrue(no.frame.contains(target), "The next answer must remain under the same finger position")
        no.tap()
        XCTAssertEqual(message.label, "မဟုတ်ဘူး")
        app.buttons["msay-tools"].tap()
        app.buttons["Done"].tap()
        XCTAssertEqual(message.label, "မဟုတ်ဘူး")
    }

    func testMSayCommunication() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-msay.direct", "NO",
                               "-msay.confirm", "NO", "-msay.large", "NO", "-msay.speak", "YES", "-msay.captions", "NO"]
        app.launch()
        func tap(_ id: String) {
            let button = app.buttons["msay-" + id]
            XCTAssertTrue(button.waitForExistence(timeout: 5), id)
            button.tap()
        }
        func exitSession() {
            tap("exit")
            XCTAssertTrue(app.buttons["msay-Quick Talk"].waitForExistence(timeout: 4))
            XCTAssertFalse(app.alerts.firstMatch.exists)
        }
        tap("Quick Talk")
        tap("tile-5")
        tap("pain")
        tap("tile-1")
        let message = app.staticTexts["msay-message"]
        XCTAssertTrue(message.waitForExistence(timeout: 4))
        XCTAssertEqual(message.label, "ရင်ဘတ်နာတယ်")
        tap("pain")
        tap("tile-2")
        XCTAssertEqual(message.label, "ရင်ဘတ် အရမ်းနာတယ်")
        tap("home")
        exitSession()
        tap("Free Talk")
        tap("tile-0")
        tap("tile-2")
        tap("tile-0")
        XCTAssertTrue(message.waitForExistence(timeout: 4))
        XCTAssertEqual(message.label, "အမေ့ကို တွေ့ချင်တယ်")
        exitSession()
        tap("Free Talk")
        XCTAssertFalse(app.buttons["msay-draft"].label.contains("အမေ"))
        exitSession()
    }
    #endif
}
