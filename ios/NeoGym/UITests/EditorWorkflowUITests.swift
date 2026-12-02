import XCTest

@MainActor
final class EditorWorkflowUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testPlanCreatedWithInlineMealCanBeEditedAndDeleted() {
        launch("nutrition/plans")
        tapNavigationButton("New plan")
        type("Workflow plan", into: app.textFields["Name"])
        tap(app.buttons["Add time slot"])
        tap(app.buttons["Add meal"])
        tapNavigationButton("New meal")
        let mealName = app.textFields.matching(NSPredicate(format: "placeholderValue == %@", "Breakfast bowl")).firstMatch
        type("Workflow meal", into: mealName)
        tap(app.buttons["Add ingredient"])
        tap(buttonStartingWith("Banana,"))
        tapNavigationButton("Create meal")
        tap(app.buttons["Add food"])
        tap(buttonStartingWith("Banana,"))
        tapNavigationButton("Create plan")

        let edit = app.navigationBars.buttons["Edit plan"]
        XCTAssertTrue(edit.waitForExistence(timeout: 10), "Creation should open the new plan without Back")
        XCTAssertTrue(app.staticTexts["Workflow plan"].exists)
        tap(edit)
        replaceText(in: app.textFields["Name"], with: "Workflow plan revised")
        let grams = app.textFields["Banana grams"]
        replaceText(in: grams, with: "0")
        tapNavigationButton("Save changes")
        let failure = app.alerts["Couldn't save plan"]
        XCTAssertTrue(failure.waitForExistence(timeout: 10), "An invalid edit must explain why it didn't save")
        tap(failure.buttons["OK"])
        replaceText(in: grams, with: "75")
        tapNavigationButton("Save changes")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ==[c] %@", "Workflow plan revised"))
            .firstMatch.waitForExistence(timeout: 10), "Detail should show the saved name without reopening it")
        tap(edit)
        let persisted = app.textFields["Name"]
        XCTAssertTrue(persisted.waitForExistence(timeout: 10))
        XCTAssertEqual((persisted.value as? String)?.lowercased(), "workflow plan revised")
        XCTAssertTrue(grams.waitForExistence(timeout: 10))
        XCTAssertEqual(grams.value as? String, "75")
        delete("Delete plan", returnsTo: "Nutrition")
        XCTAssertFalse(buttonStartingWith("Workflow plan revised").exists)
    }

    func testJournalCreateWithLabelAndDeleteReturnToTheExpectedScreen() {
        launch("me/journal")
        tapNavigationButton("New journal entry")
        type("Workflow entry", into: app.textFields["Title"])
        type("An entry for the workflow test.", into: app.textFields["Entry, markdown"])
        type("workflow", into: app.textFields["Add label"])
        tap(app.buttons["Add"])
        tapNavigationButton("Save entry")
        tapNavigationButton("Edit entry")
        delete("Delete entry", returnsTo: "Me")
        XCTAssertFalse(buttonStartingWith("Workflow entry").exists)
    }

    private func launch(_ screen: String) {
        app.launchArguments = ["--demo", "--demo-screen", screen, "--demo-reset"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["demo.banner"].firstMatch.waitForExistence(timeout: 20))
    }

    private func buttonStartingWith(_ prefix: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@", prefix)).firstMatch
    }

    private func tapNavigationButton(_ label: String) {
        tap(app.navigationBars.buttons[label])
    }

    private func type(_ text: String, into field: XCUIElement) {
        tap(field)
        field.typeText(text)
    }

    private func replaceText(in field: XCUIElement, with text: String) {
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).tap()
        let current = field.value as? String ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count) + text)
    }

    private func tap(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 10), "Missing \(element)")
        element.tap()
    }

    private func delete(_ label: String, returnsTo section: String) {
        let button = app.buttons[label]
        for _ in 0..<4 where !button.isHittable { app.swipeUp() }
        tap(button)
        tap(app.sheets.buttons[label])
        XCTAssertTrue(app.navigationBars[section].waitForExistence(timeout: 10), "Delete should return directly to the list")
    }
}
