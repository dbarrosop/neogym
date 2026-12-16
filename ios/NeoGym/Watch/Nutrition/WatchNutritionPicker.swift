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
    @State private var foods: Loadable<[Food]> = .idle
    @State private var meals: Loadable<[Meal]> = .idle
    @State private var recent: WatchRecentLogs?

    private var state: Loadable<WatchLogLibrary> {
        section == .foods ? foods.map { _ in .foods } : meals.map { _ in .meals }
    }

    var body: some View {
        WatchLogChoices(section: $section, state: state, foods: foods.value ?? [], meals: meals.value ?? [],
                        recent: recent, day: day, retry: { Task { await load() } }, submit: submit)
            .task(id: section) {
                // An empty library is also a completed load. Keep the list
                // mounted when returning from an editor in this sheet.
                if state.value == nil { await load() }
            }
            .task {
                if recent == nil { recent = try? await model.recentLogs() }
            }
    }

    private func load() async {
        let current = section
        do {
            switch current {
            case .foods:
                foods = .loading()
                let result = try await model.foods()
                if !Task.isCancelled { foods = .loaded(result) }
            case .meals:
                meals = .loading()
                let result = try await model.meals()
                if !Task.isCancelled { meals = .loaded(result) }
            }
        } catch {
            guard !Task.isCancelled else { return }
            switch current {
            case .foods: foods = .failed(message: "Couldn’t open foods.")
            case .meals: meals = .failed(message: "Couldn’t open meals.")
            }
        }
    }
}

struct WatchLogChoices: View {
    @Binding var section: WatchLogLibrary
    let state: Loadable<WatchLogLibrary>
    let foods: [Food]
    let meals: [Meal]
    var recent: WatchRecentLogs?
    let day: String
    let retry: () -> Void
    let submit: (WatchNutritionChange) -> Void
    @State private var query = ""

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 6) {
                segment
                if let error = state.errorMessage {
                    WatchNote(text: error)
                    Button("Retry", action: retry).buttonStyle(.watchCapsule())
                } else if state.value == section {
                    recentChoices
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

    /// One track with a thumb: lighter than two capsules, still 44 pt tall.
    private var segment: some View {
        HStack(spacing: 2) {
            ForEach(WatchLogLibrary.allCases, id: \.self) { choice in
                let selected = section == choice
                Button {
                    section = choice
                    query = ""
                } label: {
                    Text(choice.rawValue)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(selected ? .white : WatchPalette.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(selected ? WatchPalette.accentFill : .clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(WatchPalette.fill, in: Capsule())
    }

    /// Recently logged items of this section, above Search, until a query is typed.
    @ViewBuilder private var recentChoices: some View {
        if query.isEmpty, let recent {
            if section == .foods {
                recentRows(recent.foods(in: foods)) { food in
                    choice(.food(food), food.name, foodDetail(food))
                }
            } else {
                recentRows(recent.meals(in: meals)) { meal in
                    choice(.meal(meal), meal.name, mealDetail(meal))
                }
            }
        }
    }

    @ViewBuilder private func recentRows<Item: Identifiable, Row: View>(
        _ items: [Item], @ViewBuilder row: @escaping (Item) -> Row
    ) -> some View {
        if !items.isEmpty {
            header("Recent")
            ForEach(items, content: row)
            header("All \(section.rawValue.lowercased())")
        }
    }

    private func header(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(WatchPalette.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
            .padding(.top, 2)
            .accessibilityAddTraits(.isHeader)
    }

    private func foodDetail(_ food: Food) -> String {
        let kcal = NutritionMacroText.whole(NutritionMath.normalizeNumeric(food.kcalPer100g))
        return "\(kcal) kcal / 100 g" + (food.isPublic ? "" : " · Mine")
    }

    private func mealDetail(_ meal: Meal) -> String {
        "\(NutritionMacroText.whole(meal.macroTotals.kcal)) kcal"
    }

    @ViewBuilder private var choices: some View {
        if section == .foods {
            let matches = foods.filter { query.isEmpty || $0.name.localizedStandardContains(query) }
            if matches.isEmpty { empty }
            ForEach(matches) { food in choice(.food(food), food.name, foodDetail(food)) }
        } else {
            let matches = meals.filter { $0.matchesSearch(query) }
            if matches.isEmpty { empty }
            ForEach(matches) { meal in
                choice(.meal(meal), meal.name, mealDetail(meal))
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
