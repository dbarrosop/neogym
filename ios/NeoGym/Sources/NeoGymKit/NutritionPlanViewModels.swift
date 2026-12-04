import Combine
import Foundation

@MainActor
public final class NutritionPlansListViewModel: ObservableObject {
    @Published public private(set) var state: Loadable<[NutritionPlan]> = .idle
    @Published public var searchText = ""
    @Published public var showArchived = false
    @Published public private(set) var archiveState: Loadable<Bool> = .idle

    private let repository: any NutritionFoodMealRepositoryProtocol
    private var loadRevision = 0

    public init(repository: any NutritionFoodMealRepositoryProtocol) {
        self.repository = repository
    }

    public var plans: [NutritionPlan] { state.value ?? [] }
    public var hasArchived: Bool { plans.contains(where: \.isArchived) }
    public var isFiltered: Bool { !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    public var filteredPlans: [NutritionPlan] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let visible = showArchived ? plans : plans.filter { !$0.isArchived }
        guard !query.isEmpty else { return visible }
        return visible.filter { plan in
            plan.name.lowercased().contains(query)
                || (plan.description?.lowercased().contains(query) ?? false)
                || plan.nutritionPlanMeals.contains { slot in
                    (slot.label?.lowercased().contains(query) ?? false)
                        || (slot.meal?.name.lowercased().contains(query) ?? false)
                        || (slot.meal?.description?.lowercased().contains(query) ?? false)
                        || (slot.meal?.mealIngredients.contains { ingredient in
                            ingredient.food?.name.lowercased().contains(query) ?? false
                        } ?? false)
                }
                || plan.nutritionPlanFoods.contains { slot in
                    (slot.label?.lowercased().contains(query) ?? false)
                        || (slot.food?.name.lowercased().contains(query) ?? false)
                }
        }
    }

    public var filteredTotals: MacroTotals {
        filteredPlans.reduce(.empty) { total, plan in
            NutritionMath.addMacroTotals(total, plan.macroTotals)
        }
    }

    public func clearSearch() { searchText = "" }

    public func load() async {
        guard !archiveState.isLoading else { return }
        loadRevision += 1
        let revision = loadRevision
        state = .loading(previous: state.value)
        do {
            for try await plans in repository.nutritionPlanListUpdates() {
                guard revision == loadRevision else { return }
                state = .loaded(plans)
            }
        } catch {
            guard revision == loadRevision else { return }
            state = GraphQLDomainError.isCancellation(error)
                ? state.cancellationFallback
                : .failed(message: GraphQLDomainError.map(error).localizedDescription, previous: state.value)
        }
    }

    public func setArchived(_ archived: Bool, planId: String) async -> Bool {
        guard plans.contains(where: { $0.id == planId }), !archiveState.isLoading else { return false }
        archiveState = .loading()
        do {
            try await repository.setPlanArchived(id: planId, archived: archived)
            // An older list stream must not overwrite the confirmed write.
            loadRevision += 1
            state = .loaded(plans.map { plan in
                var plan = plan
                if plan.id == planId { plan.archived = archived }
                return plan
            })
            archiveState = .loaded(archived)
            return true
        } catch {
            archiveState = .failed(message: GraphQLDomainError.map(error).localizedDescription)
            return false
        }
    }

    public func clearArchiveFeedback() {
        if !archiveState.isLoading { archiveState = .idle }
    }

}

@MainActor
public final class NutritionPlanDetailViewModel: ObservableObject {
    @Published public private(set) var state: Loadable<NutritionPlan> = .idle
    @Published public private(set) var archiveState: Loadable<Bool> = .idle

    public let planId: String
    private let repository: any NutritionFoodMealRepositoryProtocol
    private var loadRevision = 0

    public init(planId: String, repository: any NutritionFoodMealRepositoryProtocol) {
        self.planId = planId
        self.repository = repository
    }

    public var plan: NutritionPlan? { state.value }

    public func setArchived(_ archived: Bool) async -> Bool {
        guard plan != nil, !archiveState.isLoading else { return false }
        archiveState = .loading(previous: nil)
        do {
            try await repository.setPlanArchived(id: planId, archived: archived)
            // A detail load already in flight must not overwrite this write.
            loadRevision += 1
            if var plan {
                plan.archived = archived
                state = .loaded(plan)
            }
            archiveState = .loaded(archived)
            return true
        } catch {
            archiveState = .failed(message: GraphQLDomainError.map(error).localizedDescription, previous: nil)
            return false
        }
    }

    public func load() async {
        guard !archiveState.isLoading else { return }
        loadRevision += 1
        let revision = loadRevision
        state = .loading(previous: state.value)
        do {
            var receivedValue = false
            var latestPlan: NutritionPlan?
            for try await plan in repository.nutritionPlanUpdates(id: planId) {
                guard revision == loadRevision else { return }
                receivedValue = true
                latestPlan = plan
                if let plan { state = .loaded(plan) }
            }
            if revision == loadRevision, receivedValue, latestPlan == nil {
                state = .failed(message: "Plan not found.", previous: nil)
            }
        } catch {
            guard revision == loadRevision else { return }
            state = GraphQLDomainError.isCancellation(error)
                ? state.cancellationFallback
                : .failed(message: GraphQLDomainError.map(error).localizedDescription, previous: state.value)
        }
    }
}

@MainActor
public final class NutritionPlanEditorViewModel: ObservableObject {
    @Published public private(set) var state: Loadable<NutritionPlanEditPayload> = .idle
    @Published public private(set) var saveState: Loadable<String> = .idle
    @Published public private(set) var deleteState: Loadable<String> = .idle

    public let planId: String?
    private let repository: any NutritionFoodMealRepositoryProtocol

    public init(planId: String?, repository: any NutritionFoodMealRepositoryProtocol) {
        self.planId = planId
        self.repository = repository
    }

    public var plan: NutritionPlan? { state.value?.plan }
    public var meals: [Meal] { state.value?.meals ?? [] }
    public var foods: [Food] { state.value?.foods ?? [] }
    public var initialValues: NutritionPlanFormValues? {
        if let plan { return NutritionPlanFormModel.values(from: plan) }
        return planId == nil ? .empty : nil
    }

    public func load() async {
        state = .loading(previous: state.value)
        do {
            if let planId {
                let payload = try await repository.editPlan(id: planId)
                guard payload.plan != nil else {
                    state = .failed(message: "Plan not found.", previous: nil)
                    return
                }
                state = .loaded(payload)
            } else {
                let meals = try await repository.mealsForPlanForm()
                let foods = try await repository.foodsForMealForm()
                state = .loaded(NutritionPlanEditPayload(plan: nil, meals: meals, foods: foods))
            }
        } catch where GraphQLDomainError.isCancellation(error) {
            state = state.cancellationFallback
        } catch {
            state = .failed(message: GraphQLDomainError.map(error).localizedDescription, previous: state.value)
        }
    }

    /// Inline food/meal editors refresh only picker choices. Replacing the
    /// plan here would also replace the persisted baseline of the open draft.
    public func reloadOptions() async {
        guard let current = state.value else { return }
        do {
            let meals = try await repository.mealsForPlanForm()
            let foods = try await repository.foodsForMealForm()
            state = .loaded(NutritionPlanEditPayload(plan: current.plan, meals: meals, foods: foods))
        } catch where GraphQLDomainError.isCancellation(error) {
            return
        } catch {
            state = .failed(message: GraphQLDomainError.map(error).localizedDescription, previous: current)
        }
    }

    public func create(values: NutritionPlanFormValues) async -> String? {
        saveState = .loading(previous: saveState.value)
        do {
            let id = try await repository.createPlan(values)
            saveState = .loaded(id)
            return id
        } catch {
            saveState = .failed(message: GraphQLDomainError.map(error).localizedDescription, previous: nil)
            return nil
        }
    }

    public func save(values: NutritionPlanFormValues) async -> Bool {
        guard let planId, let initialValues else {
            saveState = .failed(message: "Plan not loaded.", previous: nil)
            return false
        }
        saveState = .loading(previous: saveState.value)
        do {
            try await repository.savePlan(id: planId, initialValues: initialValues, values: values)
            saveState = .loaded(planId)
            return true
        } catch {
            saveState = .failed(message: GraphQLDomainError.map(error).localizedDescription, previous: nil)
            return false
        }
    }

    public func delete() async -> Bool {
        guard let planId else { return false }
        deleteState = .loading(previous: deleteState.value)
        do {
            try await repository.deletePlan(id: planId)
            deleteState = .loaded(planId)
            return true
        } catch {
            deleteState = .failed(message: GraphQLDomainError.map(error).localizedDescription, previous: nil)
            return false
        }
    }
}
