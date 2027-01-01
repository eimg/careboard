import XCTest

final class CareBoardUITests: XCTestCase {
    #if DEBUG && targetEnvironment(simulator)
    func testStandaloneVoicePreview() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-msay.direct", "NO"]
        app.launch()
        app.buttons["manage"].tap()
        app.buttons["msay-settings"].tap()
        app.buttons["careboard-voices"].tap()
        let preview = app.buttons["preview-htet-myat"]
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        preview.tap()
        XCTAssertTrue(app.buttons["preview-htet-myat"].label.contains("Stop"))
        preview.tap()
        XCTAssertTrue(preview.label.contains("Preview"))
    }

    private func launch(confirm: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-msay.direct", "NO", "-msay-test-board", "-msay.eye.choices", "2",
                               "-msay.speak", "NO", "-msay.captions", "NO", "-msay.confirm", confirm ? "YES" : "NO"]
        app.launch()
        continueAfterFailure = false
        return app
    }

    func testTouchConfirmationAndRepeatingAnswers() {
        let app = launch(confirm: true)
        let back = app.buttons["msay-back"]
        XCTAssertFalse(back.exists)
        app.buttons["ဟုတ် / မဟုတ်"].tap()
        XCTAssertEqual(back.label, "နောက်သို့")
        app.buttons["ဟုတ်တယ်"].tap()
        app.buttons["cancel-choice"].tap()
        XCTAssertFalse(app.staticTexts["board-output"].exists)
        app.buttons["မဟုတ်ဘူး"].tap()
        app.buttons["confirm-choice"].tap()
        XCTAssertEqual(app.staticTexts["board-output"].label, "မဟုတ်ဘူး")
        app.buttons["ဟုတ်တယ်"].tap()
        back.tap()
        XCTAssertFalse(app.buttons["confirm-choice"].exists)
        XCTAssertEqual(app.staticTexts["board-output"].label, "မဟုတ်ဘူး")
        app.buttons["ဟုတ်တယ်"].tap()
        app.buttons["confirm-choice"].tap()
        XCTAssertEqual(app.staticTexts["board-output"].label, "ဟုတ်တယ်")
        back.tap()
        XCTAssertTrue(app.buttons["manage"].waitForExistence(timeout: 4))
    }

    func testShortMessageIsCenteredWhenMuted() {
        let app = launch()
        app.buttons["ဟုတ် / မဟုတ်"].tap()
        app.buttons["ဟုတ်တယ်"].tap()
        let output = app.staticTexts["board-output"]
        let clear = app.buttons["Clear message"]
        XCTAssertTrue(output.waitForExistence(timeout: 4))
        XCTAssertTrue(clear.exists)
        XCTAssertEqual(output.frame.midX, app.frame.midX, accuracy: 3)
        XCTAssertEqual(output.frame.midY, clear.frame.midY, accuracy: 3)
    }

    func testSameLinkedPageWithGazeAndTouch() {
        let app = launch()
        app.buttons["နေ့စဉ် လိုအပ်တာများ"].tap()
        app.buttons["start-eyes"].tap()
        app.buttons["msay-eye-start"].tap()
        func select(_ index: Int) {
            let button = app.buttons["msay-eye-tile-\(index)"]
            XCTAssertTrue(button.waitForExistence(timeout: 5))
            button.tap()
        }
        select(3)
        select(3)
        select(0)
        select(0)
        XCTAssertEqual(app.staticTexts["msay-eye-text"].label, "ဘယ်ဘက် စောင်းချင်တယ်")
        app.buttons["msay-use-touch"].tap()
        XCTAssertEqual(app.staticTexts["board-output"].label, "ဘယ်ဘက် စောင်းချင်တယ်")
        app.buttons["msay-back"].tap()
        XCTAssertTrue(app.buttons["နေရာပြောင်းရန်"].waitForExistence(timeout: 4))
        app.buttons["msay-back"].tap()
        XCTAssertTrue(app.buttons["manage"].waitForExistence(timeout: 4))
    }

    func testEyeLibraryAndReturnWithoutRestartingCamera() {
        let app = launch()
        app.buttons["start-eyes"].tap()
        app.buttons["msay-eye-start"].tap()
        func choose(_ index: Int, _ title: String) {
            let button = app.buttons["msay-eye-tile-\(index)"]
            XCTAssertTrue(button.waitForExistence(timeout: 4))
            XCTAssertTrue(button.label.contains(title), button.label)
            XCTAssertFalse(app.buttons["manage"].exists)
            button.tap()
        }
        choose(0, "ဟုတ် / မဟုတ်")
        choose(0, "ဟုတ်တယ်")
        choose(2, "Controls")
        choose(1, "Clear")
        choose(2, "Controls")
        choose(1, "Pause")
        XCTAssertFalse(app.buttons["msay-eye-tile-0"].exists)
        choose(3, "Resume")
        choose(2, "Controls")
        choose(0, "နောက်သို့")
        choose(1, "နေ့စဉ် လိုအပ်တာများ")
        XCTAssertTrue(app.buttons["msay-eye-stop"].exists)
        XCTAssertFalse(app.buttons["msay-eye-start"].exists)
        app.buttons["msay-use-touch"].tap()
        XCTAssertTrue(app.buttons["ကူညီပါ"].exists)
    }

    func testCreatePreviewAndReopen() {
        let app = launch()
        let name = "Test " + UUID().uuidString.prefix(6)
        app.buttons["manage"].tap()
        app.buttons["create-board"].tap()
        let title = app.textFields["board-name"]
        title.tap()
        title.typeText(String(name))
        app.buttons["add-choice"].tap()
        let color = app.buttons["Card color"]
        XCTAssertTrue(color.waitForExistence(timeout: 4))
        color.tap()
        app.buttons["Mist blue"].tap()
        XCTAssertEqual(color.value as? String, "Mist blue")
        let label = app.descendants(matching: .any)["choice-label"].firstMatch
        label.tap()
        label.typeText("Hello")
        app.buttons["save-choice"].tap()
        app.buttons["Preview board"].tap()
        app.buttons["Hello"].tap()
        XCTAssertEqual(app.staticTexts["board-output"].label, "Hello")
        app.buttons["msay-back"].tap()
        app.buttons["save-board"].tap()
        app.buttons["close-manage"].tap()
        XCTAssertTrue(app.buttons[String(name)].waitForExistence(timeout: 4))
        app.terminate()
        app.launch()
        let saved = app.buttons[String(name)]
        if !saved.isHittable { app.swipeUp() }
        saved.tap()
        app.buttons["Hello"].tap()
        XCTAssertEqual(app.staticTexts["board-output"].label, "Hello")
        app.buttons["msay-back"].tap()
        app.buttons["manage"].tap()
        app.buttons["Manage " + name].tap()
        app.buttons["Delete"].tap()
        app.alerts.buttons["Delete"].tap()
        XCTAssertFalse(saved.exists)
    }
    #endif
}
