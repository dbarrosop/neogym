import NeoGymKit
import SwiftUI

enum WatchLogLibrary: String, CaseIterable {
    case foods = "Foods"
    case meals = "Meals"
}

struct WatchNutritionPicker: View {
    @ObservedObject var model: WatchNutritionModel
    let day: String
    let submit: (WatchNutritionChange) -> Void
    @State private var section = WatchLogLibrary.foods
    @State private var foods: [Food] = []
    @State private var meals: [Meal] = []
    @State private var state: Loadable<WatchLogLibrary> = .idle

    var body: some View {
        WatchLogChoices(section: $section, state: state, foods: foods, meals: meals,
                        day: day, retry: { Task { await load() } }, submit: submit)
            .task(id: section) { await load() }
    }

    private func load() async {
        state = .loading()
        let current = section
        do {
            switch current {
            case .foods: foods = try await model.foods()
            case .meals: meals = try await model.meals()
            }
            if current == section, !Task.isCancelled { state = .loaded(current) }
        } catch {
            if current == section, !Task.isCancelled { state = .failed(message: "Couldn’t open library.") }
        }
    }
}

struct WatchLogChoices: View {
    @Binding var section: WatchLogLibrary
    let state: Loadable<WatchLogLibrary>
    let foods: [Food]
    let meals: [Meal]
    let day: String
    let retry: () -> Void
    let submit: (WatchNutritionChange) -> Void
    @State private var query = ""

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 6) {
                HStack(spacing: 4) {
                    ForEach(WatchLogLibrary.allCases, id: \.self) { choice in
                        Button {
                            section = choice
                            query = ""
                        } label: {
                            Text(choice.rawValue).frame(minHeight: 44)
                        }
                        .buttonStyle(.watchCapsule(section == choice ? .primary : .secondary))
                        .accessibilityAddTraits(section == choice ? .isSelected : [])
                    }
                }
                if let error = state.errorMessage {
                    WatchNote(text: error)
                    Button("Retry", action: retry).buttonStyle(.watchCapsule())
                } else if state.value == section {
                    TextField("Search", text: $query)
                    choices
                } else {
                    ProgressView()
                }
            }
        }
        .navigationTitle("Add")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private var choices: some View {
        if section == .foods {
            let matches = foods.filter { query.isEmpty || $0.name.localizedStandardContains(query) }
            if matches.isEmpty { empty }
            ForEach(matches) { food in
                let kcal = NutritionMacroText.whole(NutritionMath.normalizeNumeric(food.kcalPer100g))
                choice(.food(food), food.name, "\(kcal) kcal / 100 g" + (food.isPublic ? "" : " · Mine"))
            }
        } else {
            let matches = meals.filter { $0.matchesSearch(query) }
            if matches.isEmpty { empty }
            ForEach(matches) { meal in
                choice(.meal(meal), meal.name, "\(NutritionMacroText.whole(meal.macroTotals.kcal)) kcal")
                    .disabled(meal.mealIngredients.isEmpty)
            }
        }
    }

    private var empty: some View {
        Text(query.isEmpty ? "Add \(section.rawValue.lowercased()) on iPhone first." : "No matches")
            .font(.caption).foregroundStyle(WatchPalette.textSecondary)
    }

    private func choice(_ item: WatchNutritionDraft.Item, _ name: String, _ detail: String) -> some View {
        NavigationLink {
            WatchNutritionEditor(draft: WatchNutritionDraft(item), day: day, submit: submit)
        } label: {
            WatchNutritionRow(title: name, detail: detail)
        }
        .buttonStyle(.plain)
    }
}

struct WatchPlanPicker: View {
    @ObservedObject var model: WatchNutritionModel
    let day: String
    let submit: (WatchNutritionChange) -> Void
    @State private var state: Loadable<[NutritionPlan]> = .idle

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                Text("Plan for \(day)").font(.headline)
                if let plans = state.value {
                    let current = model.state.value?.selectedPlan
                    if let current {
                        Text(current.name).font(.caption).foregroundStyle(WatchPalette.textSecondary)
                        Button("Clear plan") { submit(.selectPlan(nil)) }.buttonStyle(.watchCapsule())
                    } else if plans.isEmpty {
                        Text("Create a plan on iPhone first.").font(.caption)
                    }
                    ForEach(plans.filter { $0.id != current?.id }) { plan in
                        Button { submit(.selectPlan(plan)) } label: {
                            WatchNutritionRow(title: plan.name,
                                              detail: "\(NutritionMacroText.whole(plan.macroTotals.kcal)) kcal")
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Use this plan for \(day)")
                    }
                } else if let error = state.errorMessage {
                    WatchNote(text: error)
                    Button("Retry") { Task { await load() } }.buttonStyle(.watchCapsule())
                } else {
                    ProgressView()
                }
            }
        }
        .task { await load() }
    }

    private func load() async {
        state = .loading()
        do { state = .loaded(try await model.plans()) }
        catch { state = .failed(message: "Couldn’t load plans.") }
    }
}
