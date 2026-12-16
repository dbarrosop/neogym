import Combine
import Foundation

/// A log edit always refers to the displayed snapshot, never the current recipe.
/// A grouped food has an amount but no independent time.
public struct WatchNutritionDraft: Sendable {
    public enum Item: Sendable {
        case food(Food)
        case meal(Meal)
        case entry(NutritionLogEntry)
        case group(NutritionLogMeal)
    }

    public let item: Item
    public var name: String
    public var grams = "100"
    public var time: String

    public init(_ item: Item, now: Date = AppClock.now(), calendar: Calendar = AppClock.calendar) {
        self.item = item
        time = IntakeGrouping.currentTimeInputValue(now, calendar: calendar)
        switch item {
        case .food(let food): name = food.name
        case .meal(let meal): name = meal.name
        case .entry(let entry):
            name = entry.snapshotFoodName
            grams = NutritionMath.formatEditableDecimal(entry.grams)
            if let value = entry.slotTime { time = IntakeGrouping.timeToInputValue(value) }
        case .group(let meal):
            name = meal.name
            if let value = meal.slotTime { time = IntakeGrouping.timeToInputValue(value) }
        }
    }

    public var editsAmount: Bool {
        switch item {
        case .food, .entry: true
        case .meal, .group: false
        }
    }

    public var editsTime: Bool {
        if case .entry(let entry) = item { return entry.nutritionLogMealId == nil }
        return true
    }

    public var isNew: Bool {
        switch item {
        case .food, .meal: true
        case .entry, .group: false
        }
    }

    public var canSave: Bool {
        if editsAmount, (NutritionMath.parseMacroInput(grams) ?? 0) <= 0 { return false }
        if case .meal(let meal) = item, meal.mealIngredients.isEmpty { return false }
        return !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (!editsTime || !IntakeGrouping.timeToInputValue(time).isEmpty)
    }

    public var totals: MacroTotals {
        switch item {
        case .food(let food): return NutritionMath.macrosForGrams(input: food.macroFields, grams: .string(grams))
        case .meal(let meal): return meal.macroTotals
        case .entry(let entry):
            var snapshot = entry.loggedSnapshot
            snapshot.grams = .string(grams)
            return NutritionMath.loggedEntryMacroTotals(snapshot)
        case .group(let meal): return NutritionMath.loggedMacroTotals(meal.nutritionLogEntries.map(\.loggedSnapshot))
        }
    }
}

public enum WatchNutritionChange: Sendable {
    case save(WatchNutritionDraft)
    case delete(WatchNutritionDraft.Item)
    case selectPlan(NutritionPlan?)
    case logSlot(NutritionPlanTimeSlot<NutritionPlanEntry>, confirmedOverlap: Bool)
}

/// Serializes the entire create-day / write / reload sequence, not just the
/// mutation. A lost read-back must never invite a second insert.
@MainActor
public final class WatchNutritionModel: ObservableObject {
    @Published public private(set) var state: Loadable<DailyIntakePayload> = .idle
    @Published public private(set) var isSaving = false
    @Published public private(set) var selection: NutritionLogDateSelection
    public var date: String { selection.date }
    public var busy: Bool { state.isLoading || isSaving }

    private let repository: NutritionFoodMealRepository
    private let graphQL: WatchNutritionGraphQL
    private struct DayRead {
        let startedAt: Date
        let candidate: DailyIntakeViewModel
        let task: Task<Void, Error>
        let previous: Loadable<DailyIntakePayload>
    }
    private var dayRead: DayRead?
    private var intake: DailyIntakeViewModel
    private let didSave: @MainActor () -> Void

    public init(graphQL: any GraphQLServicing, now: Date = AppClock.now(),
                canAccess: @escaping @MainActor @Sendable () -> Bool,
                onFailure: @escaping @MainActor @Sendable (any Error) async -> Void,
                didSave: @escaping @MainActor () -> Void) {
        let scoped = WatchNutritionGraphQL(base: graphQL, canAccess: canAccess, onFailure: onFailure)
        let repository = NutritionFoodMealRepository(graphQL: scoped, dayOnly: true)
        self.repository = repository
        self.graphQL = scoped
        let selection = NutritionLogDateSelection(now: now)
        self.selection = selection
        intake = DailyIntakeViewModel(date: selection.date, repository: repository, reloadOnMissingReceipt: false)
        self.didSave = didSave
    }

    public func load(date: String? = nil, now: Date = AppClock.now()) async {
        guard !isSaving, graphQL.canAccess() else { return }
        if let dayRead {
            guard WatchRefreshSchedule.isStaleRefresh(startedAt: dayRead.startedAt, now: now) else { return }
            cancelDayRead()
        }
        var next = selection
        next.refreshToday(now: now)
        if let date { next.select(date) }
        if next.date != selection.date { state = .idle }
        selection = next

        // A replaced request can finish late. Isolate its model as well as its
        // result: future mutations must use the day that actually won the read.
        let candidate = DailyIntakeViewModel(date: next.date, repository: repository, reloadOnMissingReceipt: false)
        let task = Task { try await candidate.loadFresh() }
        let previous = state
        dayRead = DayRead(startedAt: now, candidate: candidate, task: task, previous: previous)
        state = .loading(previous: previous.value)
        let result = await task.result
        guard dayRead?.candidate === candidate else { return }
        dayRead = nil
        switch result {
        case .success where graphQL.canAccess():
            intake = candidate
            state = candidate.state
        case .failure(let error) where !(error is WatchNutritionAccessPaused) && graphQL.canAccess():
            state = .failed(message: "Couldn’t load the log. Check your connection.", previous: previous.value)
        default:
            // Account validation is temporary, not a network error. Preserve
            // any unconfirmed-write warning rather than enabling a second Log.
            state = previous
        }
    }

    /// The next eligible page/foreground transition starts a new read. Never
    /// interrupt a write, including its creation or read-back steps.
    public func cancelDayRead() {
        guard let dayRead else { return }
        self.dayRead = nil
        dayRead.task.cancel()
        state = dayRead.previous
    }

    public func foods() async throws -> [Food] { try await repository.listFoods() }
    public func meals() async throws -> [Meal] { try await repository.listMeals() }
    public func plans() async throws -> [NutritionPlan] { try await repository.listPlans().filter { !$0.isArchived } }

    /// Library IDs of the most recently logged standalone foods and meal groups,
    /// newest first and deduplicated. Only IDs are read; names and macros come
    /// from the current library so a recent row logs today's recipe.
    public func recentLogs() async throws -> WatchRecentLogs {
        let data: WatchRecentLogsData = try await graphQL.execute(
            query: WatchRecentLogs.query, variables: nil, operationName: "WatchRecentLogs"
        )
        return WatchRecentLogs(foodIds: data.nutritionLogEntries.compactMap(\.foodId),
                               mealIds: data.nutritionLogMeals.compactMap(\.mealId))
    }

    /// Returns nil for a confirmed write, even if the following read failed.
    /// A draft opened on a different day or on a since-replaced row cannot save.
    public func perform(_ change: WatchNutritionChange, for date: String, now: Date = AppClock.now()) async -> String? {
        let stale = "Log changed. Reopen this day before editing."
        guard !busy, case .loaded(let payload) = state, date == self.date else { return stale }
        if selection.date == selection.today, selection.today != DateOnly.todayLocalISO(now: now) {
            await load(now: now)
            return "The day changed. Check today's log before saving."
        }
        isSaving = true
        defer { isSaving = false }
        if case .logSlot(let slot, _) = change, slot.entries.contains(where: {
            if case .meal(let value) = $0 { return value.meal?.mealIngredients.isEmpty != false }
            return false
        }) { return "A planned meal has no foods to log." }
        guard let saved = await apply(change, to: payload) else { return stale }
        if saved {
            didSave()
            if case .loaded = intake.state {
                state = intake.state
            } else {
                state = .failed(message: "Saved. Refresh to see the updated log.", previous: payload)
            }
            return nil
        }
        // A transport failure can mean the server accepted the write. Never
        // replay a mutation or leave the old slot's one-tap Log enabled.
        state = .failed(message: "Refresh to check your log.", previous: payload)
        return "Couldn’t confirm the change. Check your log before trying again."
    }

    private func apply(_ change: WatchNutritionChange, to payload: DailyIntakePayload) async -> Bool? {
        switch change {
        case .save(let draft):
            return await save(draft, day: payload.day)
        case .delete(let item):
            switch item {
            case .entry(let entry) where payload.day?.allLogEntries.contains(entry) == true:
                return await intake.deleteEntry(id: entry.id)
            case .group(let group) where payload.day?.nutritionLogMeals.contains(group) == true:
                return await intake.deleteMealGroup(id: group.id)
            default: return nil
            }
        case .selectPlan(let plan):
            guard plan?.isArchived != true else { return nil }
            return await intake.updatePlan(nutritionPlanId: plan?.id)
        case .logSlot(let slot, let confirmed):
            let slots = NutritionTimeline.items(day: payload.day, selectedPlan: payload.selectedPlan)
            guard slots.contains(where: {
                guard case .planned(let current, let overlap) = $0 else { return false }
                return current.key == slot.key && current.entries == slot.entries && (!overlap || confirmed)
            }) else { return nil }
            return await intake.logSelectedPlanSlot(slot)
        }
    }

    private func save(_ draft: WatchNutritionDraft, day: NutritionDay?) async -> Bool? {
        guard draft.canSave else { return nil }
        switch draft.item {
        case .food(let food):
            return await intake.logFood(foodId: food.id, grams: draft.grams, slotTime: draft.time)
        case .meal(let meal):
            return await intake.logMeal(meal: meal, planSlot: nil, slotTime: draft.time)
        case .entry(let entry):
            guard day?.allLogEntries.contains(entry) == true else { return nil }
            return await intake.updateEntry(id: entry.id, grams: draft.grams, position: entry.position,
                                            slotTime: draft.editsTime ? draft.time : nil)
        case .group(let group):
            guard day?.nutritionLogMeals.contains(group) == true else { return nil }
            return await intake.updateMealGroup(id: group.id, name: draft.name, position: group.position,
                                                slotTime: draft.time)
        }
    }
}

public struct WatchRecentLogs: Sendable, Equatable {
    public static let limit = 5
    public let foodIds: [String]
    public let mealIds: [String]

    public init(foodIds: [String], mealIds: [String]) {
        self.foodIds = Self.unique(foodIds)
        self.mealIds = Self.unique(mealIds)
    }

    public func foods(in library: [Food]) -> [Food] { Self.pick(foodIds, from: library) }
    public func meals(in library: [Meal]) -> [Meal] {
        Self.pick(mealIds, from: library.filter { !$0.mealIngredients.isEmpty })
    }

    private static func unique(_ ids: [String]) -> [String] {
        var seen = Set<String>()
        return ids.filter { seen.insert($0).inserted }
    }

    private static func pick<T: Identifiable>(_ ids: [String], from library: [T]) -> [T] where T.ID == String {
        let byId = Dictionary(library.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return Array(ids.compactMap { byId[$0] }.prefix(limit))
    }

    static let query = """
    query WatchRecentLogs {
      nutritionLogEntries(
        where: { foodId: { _is_null: false }, nutritionLogMealId: { _is_null: true } }
        order_by: [{ createdAt: desc }]
        limit: 40
      ) {
        foodId
      }
      nutritionLogMeals(where: { mealId: { _is_null: false } }, order_by: [{ createdAt: desc }], limit: 20) {
        mealId
      }
    }
    """
}

private struct WatchRecentLogsData: Decodable, Sendable {
    struct Entry: Decodable, Sendable { let foodId: String? }
    struct Group: Decodable, Sendable { let mealId: String? }
    let nutritionLogEntries: [Entry]
    let nutritionLogMeals: [Group]
}

private struct WatchNutritionAccessPaused: Error {}

/// Check the live watch identity at each request boundary, including the
/// follow-up operations after creating a missing day.
private struct WatchNutritionGraphQL: GraphQLServicing {
    let base: any GraphQLServicing
    let canAccess: @MainActor @Sendable () -> Bool
    let onFailure: @MainActor @Sendable (any Error) async -> Void

    func execute<T: Decodable & Sendable>(
        _ type: T.Type, query: String, variables: [String: JSONValue]?, operationName: String?
    ) async throws -> T {
        try Task.checkCancellation()
        guard await canAccess() else { throw WatchNutritionAccessPaused() }
        let result: T
        do {
            result = try await base.execute(type, query: query, variables: variables, operationName: operationName)
        } catch {
            if !Task.isCancelled, !(error is CancellationError) { await onFailure(error) }
            throw error
        }
        try Task.checkCancellation()
        guard await canAccess() else { throw WatchNutritionAccessPaused() }
        return result
    }
}
