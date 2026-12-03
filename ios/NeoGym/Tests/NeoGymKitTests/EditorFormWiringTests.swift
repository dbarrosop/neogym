import Foundation
import XCTest

/// These SwiftUI forms live in the app target; check that retry uses the same
/// preparation path as first appearance, rather than only reloading the model.
final class EditorFormWiringTests: XCTestCase {
    func testRetryLoadsAndPreparesEachEditorFormWithoutReplacingADraft() throws {
        let editors = [
            ("Nutrition/MealEditorViews", "MealCreateView", "Meal"),
            ("Nutrition/MealEditorViews", "MealEditView", "Meal"),
            ("Nutrition/MealEditorViews", "QuickFoodEditorSheet", "Food"),
            ("Nutrition/FoodDetailAndFormViews", "FoodEditView", "Food"),
            ("JournalViews", "JournalEntryCreateView", "JournalEntry"),
            ("JournalViews", "JournalEntryEditView", "JournalEntry"),
            ("WorkoutFormViews", "WorkoutEditView", "Workout")
        ]
        let app = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("App")
        for (file, editor, form) in editors {
            let source = try String(contentsOf: app.appendingPathComponent("\(file).swift"), encoding: .utf8)
            let start = try XCTUnwrap(source.range(of: "struct \(editor): View {"))
            let afterStart = source[start.upperBound...]
            let end = try XCTUnwrap(afterStart.range(of: "\n}\n"))
            let view = afterStart[..<end.lowerBound]
            XCTAssertTrue(view.contains(".task { await loadFormIfNeeded() }"), editor)
            let retry = #"case let \.failed[^\n]*:\s*SectionShell[^\n]*\{\s*AppErrorStateView[^\n]*\{\s*Task \{ await loadFormIfNeeded\(\) \}"#
            XCTAssertNotNil(view.range(of: retry, options: .regularExpression), editor)
            let prepare = #"private func loadFormIfNeeded\(\) async \{\s*"#
                + #"guard form == nil, !editor\.state\.isLoading else \{ return \}\s*await editor\.load\(\)\s*"#
                + #"if case \.loaded = editor\.state, let initialValues = editor\.initialValues \{\s*form = "#
                + form + #"FormModel\(initialValues: initialValues\)"#
            XCTAssertNotNil(view.range(of: prepare, options: .regularExpression), editor)
        }
    }
}
