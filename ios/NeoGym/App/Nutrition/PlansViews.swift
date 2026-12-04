import NeoGymKit
import SwiftUI

struct PlansListView: View {
    @StateObject private var viewModel: NutritionPlansListViewModel
    let repository: any NutritionFoodMealRepositoryProtocol
    let reloadToken: Int
    let onEdit: (String) -> Void
    let onArchiveChanged: () -> Void
    let onAppliedToToday: () -> Void

    @State private var applyState: Loadable<String> = .idle

    init(
        repository: any NutritionFoodMealRepositoryProtocol,
        reloadToken: Int,
        onEdit: @escaping (String) -> Void,
        onArchiveChanged: @escaping () -> Void,
        onAppliedToToday: @escaping () -> Void
    ) {
        _viewModel = StateObject(wrappedValue: NutritionPlansListViewModel(repository: repository))
        self.repository = repository
        self.reloadToken = reloadToken
        self.onEdit = onEdit
        self.onArchiveChanged = onArchiveChanged
        self.onAppliedToToday = onAppliedToToday
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NeoGymTheme.spacingSM) {
                AreaSectionHeader()
                search
                if viewModel.hasArchived || viewModel.showArchived {
                    FilterChip(title: "Show archived", isSelected: viewModel.showArchived) {
                        viewModel.showArchived.toggle()
                    }
                }
                if viewModel.isFiltered, !viewModel.filteredPlans.isEmpty {
                    MacroSummaryView(
                        totals: viewModel.filteredTotals,
                        title: "Filtered plan totals",
                        description: viewModel.filteredPlans.count == 1
                            ? "Totals for the single matching one-day plan."
                            : "Combined totals across all \(viewModel.filteredPlans.count) matching one-day plans.",
                        compact: true
                    )
                }
                actionFeedback
                content
            }
            .frame(maxWidth: NeoGymTheme.contentMaxWidth)
            .padding(.horizontal, NeoGymTheme.screenHorizontalPadding)
            .padding(.bottom, NeoGymTheme.spacingXL)
            .frame(maxWidth: .infinity)
        }
        .swipeActionsContainer()
        .task { if case .idle = viewModel.state { await viewModel.load() } }
        .onChange(of: reloadToken) { Task { await viewModel.load() } }
        .refreshable { await viewModel.load() }
    }

    private var search: some View {
        SearchField(placeholder: "Search plans or meals", text: $viewModel.searchText, onClear: { viewModel.clearSearch() })
    }

    private var emptyTitle: String { viewModel.hasArchived ? "No active plans" : "No plans yet" }

    private var emptyMessage: String {
        viewModel.hasArchived
            ? "Turn on Show archived to see and restore them."
            : "Create a reusable day template with the + button."
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .idle:
            AppLoadingStateView(title: "Loading plans")
        case .loading where viewModel.plans.isEmpty:
            AppLoadingStateView(title: "Loading plans")
        case let .failed(message, _) where viewModel.plans.isEmpty:
            AppErrorStateView(title: "Couldn't load plans", message: message) { Task { await viewModel.load() } }
                .cardSurface()
        default:
            if viewModel.filteredPlans.isEmpty {
                AppEmptyStateView(
                    title: viewModel.isFiltered ? "No plans match this search" : emptyTitle,
                    message: viewModel.isFiltered ? "Clear the search or try another meal or food name." : emptyMessage,
                    systemImage: "fork.knife",
                    actionTitle: viewModel.isFiltered ? "Clear" : nil,
                    action: viewModel.clearSearch
                )
            } else {
                VStack(spacing: 0) {
                    ForEach(viewModel.filteredPlans) { plan in
                        NavigationLink(value: NutritionRoute.planDetail(plan.id)) {
                            PlanListRow(item: plan)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { planActions(plan) }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if !plan.isArchived, !isBusy {
                                Button("Use for today", systemImage: "calendar") { useForToday(plan) }
                                    .tint(NeoGymTheme.accent)
                            }
                        }
                        if plan.id != viewModel.filteredPlans.last?.id { RowSeparator() }
                    }
                }
                .cardSurface()
            }
        }
    }

    @ViewBuilder
    private var actionFeedback: some View {
        if applyState.isLoading || viewModel.archiveState.isLoading {
            ProgressView(applyState.isLoading ? "Updating today's plan…" : "Updating plan…")
        }
        if let error = applyState.errorMessage ?? viewModel.archiveState.errorMessage {
            FeedbackBanner(message: error)
        } else if let message = applyState.value {
            FeedbackBanner(message: message, tone: .info)
        }
    }

    private var isBusy: Bool { applyState.isLoading || viewModel.archiveState.isLoading }

    @ViewBuilder
    private func planActions(_ plan: NutritionPlan) -> some View {
        if !plan.isArchived {
            Button("Use for today", systemImage: "calendar") { useForToday(plan) }
                .disabled(isBusy)
        }
        Button("Edit plan", systemImage: "pencil") { onEdit(plan.id) }
            .disabled(isBusy)
        Button(plan.isArchived ? "Restore plan" : "Archive plan", systemImage: "archivebox") {
            guard !isBusy else { return }
            applyState = .idle
            Task {
                if await viewModel.setArchived(!plan.isArchived, planId: plan.id) {
                    onArchiveChanged()
                }
            }
        }
        .disabled(isBusy)
    }

    private func useForToday(_ plan: NutritionPlan) {
        guard !isBusy, !plan.isArchived else { return }
        viewModel.clearArchiveFeedback()
        applyState = .loading()
        Task {
            applyState = await DailyIntakeViewModel.usePlanForToday(plan, repository: repository)
            if case .loaded = applyState { onAppliedToToday() }
        }
    }
}

private struct PlanListRow: View {
    let item: NutritionPlan

    var body: some View {
        let totals = item.macroTotals
        let slots = NutritionPlanGrouping.groupPlanEntriesByTimeSlot(item.sortedEntries).count
        ListRow(
            title: item.name,
            subtitle: (item.isArchived ? "Archived · " : "") + "\(slots) slot\(slots == 1 ? "" : "s") · P \(MetricFormat.whole(totals.protein)) · "
                + "C \(MetricFormat.whole(totals.carbs)) · F \(MetricFormat.whole(totals.fat)) g",
            trailingValue: MetricFormat.whole(totals.kcal),
            trailingCaption: "kcal"
        )
    }
}
