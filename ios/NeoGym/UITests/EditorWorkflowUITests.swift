import XCTest

@MainActor
final class EditorWorkflowUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testExerciseCreateAndEditOnlyOwnCatalogRows() {
        launch("train/exercises")
        tap(buttonStartingWith("Barbell bench press"))
        XCTAssertTrue(app.navigationBars["Barbell bench press"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.navigationBars.buttons["Edit exercise"].exists)
        tap(app.navigationBars.buttons.firstMatch)

        tapNavigationButton("New exercise")
        let create = app.navigationBars.buttons["Create exercise"]
        XCTAssertFalse(create.isEnabled)
        type("Belt squat", into: app.textFields["Name"])
        tap(app.descendants(matching: .any)["exercise-choice-Primary muscle"].firstMatch)
        tap(app.buttons["Quadriceps"])
        tap(create)

        let edit = app.navigationBars.buttons["Edit exercise"]
        XCTAssertTrue(edit.waitForExistence(timeout: 10), "Creation replaces the form with detail")
        tap(edit)
        replaceText(in: app.textFields["Name"], with: "Paused belt squat")
        tapNavigationButton("Save")
        XCTAssertTrue(app.navigationBars["Paused belt squat"].waitForExistence(timeout: 10))
        tap(edit)
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        XCTAssertEqual(name.value as? String, "Paused belt squat")
        tapNavigationButton("Cancel")
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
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

    func testWorkoutDragAndTapReorderSaveTheDraftInOrder() {
        launch("train/workouts")
        tap(buttonStartingWith("Strength foundation"))
        tapNavigationButton("Edit workout")
        let bench = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Barbell bench press")).firstMatch
        let row = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Dumbbell row")).firstMatch
        let raise = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Lateral raise")).firstMatch
        for _ in 0..<4 where !raise.isHittable { app.swipeUp() }
        XCTAssertTrue(bench.isHittable && raise.isHittable)
        XCTAssertLessThan(bench.frame.midY, raise.frame.midY)
        bench.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(
            forDuration: 0.7,
            thenDragTo: raise.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1.15)),
            withVelocity: .slow,
            thenHoldForDuration: 0.2
        )
        XCTAssertGreaterThan(bench.frame.midY, raise.frame.midY, "Dragging should move the first draft row to the end")
        tap(app.buttons["Options for Barbell bench press"])
        tap(app.buttons["Move up"])
        XCTAssertLessThan(bench.frame.midY, raise.frame.midY)
        tapNavigationButton("Save changes")
        tapNavigationButton("Edit workout")
        for _ in 0..<4 where !raise.isHittable { app.swipeUp() }
        XCTAssertTrue(bench.isHittable && row.isHittable && raise.isHittable)
        XCTAssertLessThan(row.frame.midY, bench.frame.midY)
        XCTAssertLessThan(bench.frame.midY, raise.frame.midY)
    }

    func testSessionHeaderHoldAndSetSwipeKeepTapAndConfirmationPaths() {
        launch("train/session/current")
        let header = buttonStartingWith("Barbell bench press,")
        let options = app.buttons["Options for Barbell bench press"]
        let nextSet = app.buttons["Log set 2"]
        tap(header)
        XCTAssertTrue(options.waitForNonExistence(timeout: 5))
        XCTAssertTrue(header.label.contains("kg"), "The collapsed button includes the logged summary")
        let summaryArea = header.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.8))
        summaryArea.press(forDuration: 0.8)
        XCTAssertTrue(app.buttons["Exercise details"].waitForExistence(timeout: 5))
        tap(app.buttons["Remove from session"])
        dismissConfirmation("Remove Barbell bench press?")
        XCTAssertFalse(nextSet.exists, "Holding must not expand the card or remove the exercise")
        summaryArea.tap()
        XCTAssertTrue(options.waitForExistence(timeout: 5), "Tapping the summary expands the card with its Options menu")

        let set = buttonStartingWith("1,")
        reveal(set)
        tap(set)
        XCTAssertTrue(app.navigationBars["Edit set 1"].waitForExistence(timeout: 5))
        tap(app.navigationBars.buttons["Cancel"])
        reveal(set)
        set.swipeLeft(velocity: .slow)
        XCTAssertTrue(set.exists && nextSet.exists, "Even a full swipe must not delete the set")
        XCTAssertFalse(app.sheets.firstMatch.exists)
        let delete = buttonStartingWith("Delete set")
        tap(delete)
        dismissConfirmation("Delete set 1 from Barbell bench press?")
        XCTAssertTrue(set.exists)
        if !delete.isHittable { set.swipeLeft(velocity: .slow) }
        tap(delete)
        tap(app.sheets.buttons["Delete set"])
        XCTAssertTrue(set.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Log set 1"].exists)
        XCTAssertFalse(app.buttons["Skip rest"].exists)
    }

    func testCollapsedCardioSummaryIsPartOfTheSameButton() {
        launch("train/session/current")
        tapNavigationButton("Add exercise")
        tap(buttonStartingWith("Treadmill run"))
        tap(app.buttons["Add 1"])
        let cardio = buttonStartingWith("Treadmill run,")
        XCTAssertTrue(cardio.waitForExistence(timeout: 10))
        reveal(cardio)
        XCTAssertTrue(cardio.label.contains("No entries yet"))
        XCTAssertFalse(app.buttons["No entries yet"].exists, "The summary must not be a second button")
        cardio.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.8)).tap()
        XCTAssertTrue(app.buttons["Add entry"].waitForExistence(timeout: 5))
    }

    func testWorkoutSwipeOnlyStartsAfterTappingTheAction() {
        launch("train/workouts")
        let workout = buttonStartingWith("Strength foundation")
        reveal(workout)
        workout.swipeLeft(velocity: .slow)
        XCTAssertTrue(app.navigationBars["Train"].exists, "Swiping leaves the user in the library")
        tap(buttonStartingWith("Start session"))
        XCTAssertTrue(app.navigationBars.buttons["Add exercise"].waitForExistence(timeout: 10))
    }

    func testPlanSwipeOnlyAppliesAfterTappingTheAction() {
        launch("nutrition/log")
        let selection = app.buttons["Selected nutrition plan"]
        tap(selection)
        tap(app.buttons["No plan"])
        XCTAssertEqual(selection.value as? String, "No plan")
        tap(app.buttons["Plans"])
        let plan = buttonStartingWith("Training day")
        reveal(plan)
        plan.swipeLeft(velocity: .slow)
        let applied = app.staticTexts["Today now follows Training day."]
        XCTAssertFalse(applied.exists, "Swiping alone must not apply the plan")
        tap(buttonStartingWith("Use for today"))
        XCTAssertTrue(applied.waitForExistence(timeout: 5))
        tap(app.buttons["Log"])
        XCTAssertTrue(selection.waitForExistence(timeout: 5))
        XCTAssertEqual(selection.value as? String, "Training day")
    }

    func testLoggedMealChildSwipeDeletesOnlyThatFoodAfterConfirmation() {
        launch("nutrition/log")
        let food = buttonStartingWith("Greek yogurt")
        let slot = buttonStartingWith("07:30, logged")
        if !food.exists {
            reveal(slot)
            tap(slot)
        }
        reveal(food)
        let meal = buttonStartingWith("Yogurt and oats")
        XCTAssertTrue(meal.exists && buttonStartingWith("Rolled oats").exists)
        food.swipeLeft(velocity: .slow)
        XCTAssertTrue(food.exists)
        XCTAssertFalse(app.sheets.firstMatch.exists)
        let delete = buttonStartingWith("Delete entry")
        tap(delete)
        dismissConfirmation("Delete Greek yogurt?")
        XCTAssertTrue(food.exists)
        if !delete.isHittable { food.swipeLeft(velocity: .slow) }
        tap(delete)
        tap(app.sheets.buttons["Delete entry"])
        XCTAssertTrue(food.waitForNonExistence(timeout: 5))
        XCTAssertTrue(meal.exists && buttonStartingWith("Rolled oats").exists)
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

    private func dismissConfirmation(_ title: String) {
        let prompt = app.staticTexts[title]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        let cancel = app.sheets.buttons["Cancel"]
        if cancel.exists {
            tap(cancel)
        } else {
            // iOS can anchor a confirmation in a popover without a Cancel button.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.55)).tap()
        }
        XCTAssertTrue(prompt.waitForNonExistence(timeout: 5))
    }

    private func reveal(_ element: XCUIElement) {
        for _ in 0..<4 where !element.isHittable { app.swipeUp() }
        XCTAssertTrue(element.isHittable, "Missing visible row: \(element)")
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
