import NeoGymKit
import SwiftUI

/// The host supplies only in-memory values and inert closures. The example day
/// matches the other watch pages' 1,461 kcal of a planned 2,243.
struct GalleryWatchNutrition: View {
    let page: String
    private let fixture = NutritionFixture()

    @ViewBuilder var body: some View {
        switch page {
        case "nutrition-overview":
            WatchNutritionOverview(payload: fixture.day, day: "Today",
                                   now: IntakeGrouping.currentTimeInputValue(GalleryFixtures.now, calendar: GalleryFixtures.calendar),
                                   add: {}, log: {}, logSlot: { _ in })
                .navigationTitle("Nutrition")
        case "nutrition-day", "nutrition-logged", "nutrition-empty":
            ScrollViewReader { proxy in
                WatchNutritionDayLog(
                    payload: page == "nutrition-empty" ? fixture.empty : fixture.day, day: "Today",
                    changeDay: { _ in }, present: { _ in }, log: { _ in }, refresh: {},
                    openingTime: IntakeGrouping.currentTimeInputValue(GalleryFixtures.now, calendar: GalleryFixtures.calendar)
                )
                .task {
                    guard page == "nutrition-logged" else { return }
                    // Let the lazy timeline register its scroll targets first.
                    await Task.yield()
                    proxy.scrollTo("logged-12:45", anchor: .top)
                }
            }
            .navigationTitle("Day log")
            .navigationBarTitleDisplayMode(.inline)
        case "nutrition-plan":
            ScrollView {
                WatchPlannedSlot(slot: fixture.dinner, overlap: false, next: true, log: { _ in })
            }
            .navigationTitle("Day log")
            .navigationBarTitleDisplayMode(.inline)
        case "nutrition-foods":
            WatchLogChoices(section: .constant(.foods), state: .loaded(.foods), foods: fixture.foods,
                            meals: [], recent: WatchRecentLogs(foodIds: ["Banana", "Greek yogurt"], mealIds: []),
                            day: "Today", retry: {}, submit: { _ in })
        case "nutrition-time":
            WatchEatenTime(time: .constant("10:15"))
        case "nutrition-amount":
            WatchPortionPicker(grams: .constant("175"))
        case "nutrition-add": editor(.food(fixture.foods[0]))
        case "nutrition-edit": editor(.entry(fixture.banana))
        case "nutrition-meal": editor(.group(fixture.breakfast)).defaultScrollAnchor(.bottom)
        case "nutrition-ingredient": editor(.entry(fixture.breakfast.nutritionLogEntries[1]))
        default: fatalError("Unknown watch nutrition fixture")
        }
    }

    private func editor(_ item: WatchNutritionDraft.Item) -> some View {
        WatchNutritionEditor(draft: WatchNutritionDraft(item, now: GalleryFixtures.now, calendar: GalleryFixtures.calendar),
                             day: "Today", submit: { _ in })
    }
}

private struct NutritionFixture {
    let foods: [Food]
    let banana: NutritionLogEntry
    let breakfast: NutritionLogMeal
    let day: DailyIntakePayload
    let empty = DailyIntakePayload(day: nil, nutritionPlans: [], meals: [], foods: [])
    let dinner: NutritionPlanTimeSlot<NutritionPlanEntry>

    init() {
        let oats = Self.food("Rolled oats", 380, 13, 66, 7)
        let yogurt = Self.food("Greek yogurt", 100, 10, 4, 5)
        let rice = Self.food("Chicken rice bowl", 210.5, 14, 24, 6)
        let fruit = Self.food("Banana", 89, 1, 23, 0.3)
        let pasta = Self.food("Pesto pasta", 195.5, 8, 24, 7.5)
        foods = [yogurt, fruit, rice, pasta, oats]
        banana = Self.entry(fruit, 100, time: "10:15")
        breakfast = NutritionLogMeal(id: "bowl", name: "Breakfast bowl", slotTime: "08:00", position: 0,
                                     nutritionLogEntries: [
                                        Self.entry(oats, 100, group: "bowl"),
                                        Self.entry(yogurt, 150, group: "bowl")
                                     ])
        let portions = [(oats, 100.0, "08:00"), (yogurt, 150.0, "08:00"), (fruit, 100.0, "10:15"),
                        (rice, 400.0, "12:45"), (pasta, 400.0, "19:00")]
        let plan = NutritionPlan(id: "plan", name: "Training day", nutritionPlanFoods: portions.enumerated().map {
            let (food, grams, time) = $0.element
            return NutritionPlanFoodSlot(id: food.id, foodId: food.id, grams: .number(grams),
                                         slotTime: time, position: $0.offset, food: food)
        })
        dinner = NutritionPlanGrouping.groupPlanEntriesByTimeSlot(plan.sortedEntries).last!
        let log = NutritionDay(id: "day", logDate: "2025-01-15", nutritionPlanId: plan.id, nutritionPlan: plan,
                               nutritionLogMeals: [breakfast], nutritionLogEntries: [banana, Self.entry(rice, 400, time: "12:45")])
        day = DailyIntakePayload(day: log, nutritionPlans: [plan], meals: [], foods: [])
    }

    private static func food(_ name: String, _ kcal: Double, _ protein: Double, _ carbs: Double, _ fat: Double) -> Food {
        Food(id: name, name: name, isPublic: name != "Greek yogurt", kcalPer100g: .number(kcal),
             fatPer100g: .number(fat), carbsPer100g: .number(carbs), proteinPer100g: .number(protein),
             fiberPer100g: .integer(0), sugarPer100g: .integer(0))
    }

    private static func entry(_ food: Food, _ grams: Double, group: String? = nil, time: String? = nil) -> NutritionLogEntry {
        NutritionLogEntry(id: food.id, nutritionLogMealId: group, foodId: food.id, grams: .number(grams),
                          position: 0, slotTime: time, snapshotFoodName: food.name, snapshotKcalPer100g: food.kcalPer100g,
                          snapshotFatPer100g: food.fatPer100g, snapshotCarbsPer100g: food.carbsPer100g,
                          snapshotProteinPer100g: food.proteinPer100g, snapshotFiberPer100g: food.fiberPer100g,
                          snapshotSugarPer100g: food.sugarPer100g)
    }
}
