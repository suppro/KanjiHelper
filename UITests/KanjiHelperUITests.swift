import XCTest

final class KanjiHelperUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testTextbookContextAndWordQuizSaveProgress() {
        let app = launch()
        openFirstN4Page(app)
        app.buttons["quizContextKanji"].tap()
        XCTAssertTrue(app.staticTexts["quizPrompt"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["quizPrompt"].label, "□者")
        XCTAssertEqual(app.staticTexts["quizContext"].label, "いしゃ · врач")
        choice(app, "医").tap()
        XCTAssertTrue(app.staticTexts["父は医者です。"].exists)
        app.buttons["closeSession"].tap()

        app.buttons["reviewWords"].tap()
        app.alerts.buttons["Начать новое занятие"].tap()
        XCTAssertEqual(app.staticTexts["quizPrompt"].label, "医者")
        choice(app, "いしゃ · врач").tap()
        XCTAssertTrue(app.staticTexts["quizExample"].exists)
        app.buttons["nextTask"].tap()
        XCTAssertEqual(app.staticTexts["quizPrompt"].label, "歯医者")

        app.terminate()
        app.launch()
        app.buttons["beginDaily"].tap()
        XCTAssertEqual(app.staticTexts["quizPrompt"].label, "歯医者")
        app.buttons["closeSession"].tap()
        app.tabBars.buttons["Прогресс"].tap()
        XCTAssertTrue(app.staticTexts["weeklyActivity"].waitForExistence(timeout: 5))
        let progress = app.descendants(matching: .any)["readingSuccess"].firstMatch
        for _ in 0..<4 where !progress.exists { app.swipeUp() }
        XCTAssertTrue(progress.waitForExistence(timeout: 5))
        XCTAssertTrue(progress.label.contains("1") || progress.value as? String == "1")
    }

    @MainActor
    func testKanjiQuizChoicesAndFeedbackSurviveRelaunch() {
        let app = launch()
        openFirstN4Page(app)
        app.buttons["kanji-医"].tap()
        app.buttons["practice-meaning"].tap()
        XCTAssertEqual(app.staticTexts["quizPrompt"].label, "医")
        let options = (0..<4).map { app.buttons["quizChoice-\($0)"].label }
        XCTAssertEqual(Set(options).count, 4)

        app.terminate()
        app.launch()
        app.buttons["beginDaily"].tap()
        XCTAssertEqual((0..<4).map { app.buttons["quizChoice-\($0)"].label }, options)
        let incorrect = options.firstIndex { $0 != "медицина, врач" }!
        app.buttons["quizChoice-\(incorrect)"].tap()
        XCTAssertEqual(choice(app, "медицина, врач").value as? String, "Правильный ответ")
        XCTAssertEqual(app.buttons["quizChoice-\(incorrect)"].value as? String, "Ваш ответ")
        app.buttons["closeSession"].tap()

        openFirstN4Page(app)
        app.buttons["kanji-医"].tap()
        app.buttons["practice-recognition"].tap()
        app.alerts.buttons["Начать новое занятие"].tap()
        XCTAssertEqual(app.staticTexts["quizPrompt"].label, "медицина, врач")
        choice(app, "医").tap()
        app.buttons["nextTask"].tap()
        XCTAssertTrue(app.staticTexts["Занятие завершено"].exists)
    }

    @MainActor
    func testTypedReadingSavesDraftAndGradesAnswer() {
        let app = launch()
        openFirstN4Page(app)
        app.buttons["quizTypedReading"].tap()
        let input = app.textFields["readingInput"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["quizPrompt"].label, "医者")
        XCTAssertFalse(app.buttons["checkReading"].isEnabled)
        input.tap()
        input.typeText("sha")

        app.terminate()
        app.launch()
        app.buttons["beginDaily"].tap()
        XCTAssertEqual(input.value as? String, "sha")
        app.buttons["checkReading"].tap()
        XCTAssertEqual(app.staticTexts["readingCorrect"].label, "いしゃ")
        XCTAssertTrue(app.staticTexts["Нужно повторить"].exists)
        XCTAssertTrue(app.staticTexts["readingDiagnostic"].exists)

        app.buttons["nextTask"].tap()
        XCTAssertEqual(app.staticTexts["quizPrompt"].label, "歯医者")
        input.tap()
        input.typeText("haisha")
        app.buttons["checkReading"].tap()
        XCTAssertEqual(app.staticTexts["readingCorrect"].label, "はいしゃ")
        XCTAssertTrue(app.staticTexts["Верно"].exists)
    }

    @MainActor
    func testFocusedQuizzesShowDifferencesAndSourceSentence() {
        let app = launch()
        let similar = app.buttons["similarKanjiQuiz"]
        for _ in 0..<4 where !similar.isHittable { app.swipeUp() }
        similar.tap()
        XCTAssertTrue(app.buttons["quizChoice-0"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["quizChoice-1"].exists)
        XCTAssertFalse(app.buttons["quizChoice-2"].exists)
        app.buttons["quizUnknown"].tap()
        XCTAssertTrue(app.staticTexts["comparisonNote"].exists)
        app.buttons["closeSession"].tap()

        let sentences = app.buttons["sentenceQuiz"]
        for _ in 0..<4 where !sentences.isHittable { app.swipeUp() }
        sentences.tap()
        app.alerts.buttons["Начать новое занятие"].tap()
        XCTAssertTrue(app.staticTexts["quizPrompt"].label.contains("［　］"))
        app.buttons["quizUnknown"].tap()
        let example = app.staticTexts["quizExample"]
        XCTAssertTrue(example.exists)
        XCTAssertFalse(example.label.contains("［　］"))
    }

    @MainActor
    func testDailySummaryStartsAnotherRound() {
        let app = launch()
        app.buttons["beginDaily"].tap()
        let completed = app.staticTexts["Дневной план выполнен"]
        for _ in 0..<48 {
            if completed.exists { break }
            app.buttons["quizUnknown"].tap()
            app.buttons["nextTask"].tap()
        }
        XCTAssertTrue(completed.exists)
        app.buttons["startExtraRound"].tap()
        XCTAssertTrue(app.staticTexts["quizPrompt"].exists)
        XCTAssertFalse(completed.exists)
        app.buttons["closeSession"].tap()
        XCTAssertTrue(app.buttons["beginDaily"].exists)
    }

    @MainActor
    func testMinnaLessonAndKnownWords() {
        let app = launch()
        app.tabBars.buttons["Учебник"].tap()
        app.buttons["textbook-N4"].tap()
        app.buttons["minna-N4"].tap()
        XCTAssertTrue(app.buttons["minnaLesson-26"].waitForExistence(timeout: 5))
        app.navigationBars.firstMatch.buttons.firstMatch.tap()
        app.navigationBars.firstMatch.buttons.firstMatch.tap()

        app.buttons["textbook-N5"].tap()
        app.buttons["minna-N5"].tap()
        app.buttons["minnaLesson-1"].tap()
        app.buttons["word-わたし"].tap()
        let mark = app.buttons["knownToggle"]
        XCTAssertTrue(mark.waitForExistence(timeout: 5))
        mark.tap()
        XCTAssertTrue(mark.label.contains("Вернуть"))
        app.navigationBars.firstMatch.buttons.firstMatch.tap()
        let progress = app.descendants(matching: .any)["unitProgress"].firstMatch
        XCTAssertTrue(progress.waitForExistence(timeout: 5))
        XCTAssertTrue(progress.label.contains("1 из"))
        let hideMastered = app.buttons["hideMasteredCards"]
        XCTAssertTrue(hideMastered.exists)
        hideMastered.tap()
        XCTAssertTrue(app.buttons["word-わたし"].waitForNonExistence(timeout: 5))

        app.navigationBars.firstMatch.buttons.firstMatch.tap()
        app.segmentedControls.buttons["В работе"].tap()
        XCTAssertTrue(app.buttons["minnaLesson-1"].exists)
        XCTAssertTrue(app.buttons["minnaLesson-2"].waitForNonExistence(timeout: 5))
        app.buttons["continueTextbook"].tap()
        XCTAssertTrue(app.navigationBars["Урок 1"].exists)
        app.buttons["minnaQuiz"].tap()
        XCTAssertEqual(app.staticTexts["quizPrompt"].label, "わたしたち")
        app.buttons["sessionActions"].tap()
        app.buttons["markCurrentKnown"].tap()
        XCTAssertEqual(app.staticTexts["quizPrompt"].label, "あなた")
    }

    @MainActor
    func testKanjiGridMarksAndRestoresCard() {
        let app = launch()
        app.tabBars.buttons["Прогресс"].tap()
        app.buttons["openKanjiBoard"].tap()
        let tile = app.buttons["boardTile-医"]
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        app.buttons["kanjiBoardMarkMode"].tap()
        tile.tap()
        XCTAssertTrue(tile.label.contains("Уже знаю"))
        app.buttons["kanjiBoardMarkMode"].tap()
        tile.tap()
        let mark = app.buttons["knownToggle"]
        XCTAssertTrue(mark.label.contains("Вернуть"))
        mark.tap()
        XCTAssertTrue(mark.label.contains("Отметить"))
    }

    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["KANJIHELPER_TEST_STATE"] = UUID().uuidString
        app.launch()
        return app
    }

    @MainActor
    private func openFirstN4Page(_ app: XCUIApplication) {
        app.tabBars.buttons["Учебник"].tap()
        app.buttons["textbook-N4"].tap()
        app.buttons["textbookPages-N4"].tap()
        let first = app.buttons["page-N4-1"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertLessThan(first.frame.minY, app.buttons["page-N4-2"].frame.minY)
        first.tap()
    }

    @MainActor
    private func choice(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label == %@", "quizChoice-", label))
            .firstMatch
    }
}
