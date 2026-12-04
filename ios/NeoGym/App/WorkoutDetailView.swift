import NeoGymKit
import SwiftUI

struct WorkoutDetailView: View {
    @StateObject private var viewModel: WorkoutDetailViewModel
    let workoutsRepository: any WorkoutsRepositoryProtocol
    let exercisesRepository: any ExercisesRepositoryProtocol
    let currentUserId: String?
    var onSessionStarted: (String) -> Void
    var onDeleted: () -> Void
    var onArchiveChanged: () -> Void


    init(
        workoutId: String,
        workoutsRepository: any WorkoutsRepositoryProtocol,
        exercisesRepository: any ExercisesRepositoryProtocol,
        currentUserId: String?,
        onSessionStarted: @escaping (String) -> Void,
        onDeleted: @escaping () -> Void,
        onArchiveChanged: @escaping () -> Void
    ) {
        _viewModel = StateObject(
            wrappedValue: WorkoutDetailViewModel(workoutId: workoutId, repository: workoutsRepository)
        )
        self.workoutsRepository = workoutsRepository
        self.exercisesRepository = exercisesRepository
        self.currentUserId = currentUserId
        self.onSessionStarted = onSessionStarted
        self.onDeleted = onDeleted
        self.onArchiveChanged = onArchiveChanged
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                content
            }
            .frame(maxWidth: NeoGymTheme.contentMaxWidth)
            .padding(.horizontal, NeoGymTheme.screenHorizontalPadding)
            .padding(.top, NeoGymTheme.spacingXS)
            .padding(.bottom, NeoGymTheme.spacingXL)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(viewModel.workout?.name ?? "Workout")
        .navigationBarTitleDisplayMode(.inline)
        // The name is the content's Title 2; keep it for Back labels only.
        .toolbar(removing: .title)
        .toolbar { editToolbar }
        .task { await viewModel.load() }
        .refreshable { await viewModel.load() }
    }

    @ToolbarContentBuilder
    private var editToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            if let workout = viewModel.workout, workout.canEdit(currentUserId: currentUserId) {
                NavigationLink {
                    WorkoutEditView(
                        workoutId: viewModel.workoutId,
                        workoutsRepository: workoutsRepository,
                        exercisesRepository: exercisesRepository,
                        currentUserId: currentUserId,
                        onSaved: { Task { await viewModel.load() } },
                        onDeleted: onDeleted
                    )
                } label: {
                    Text("Edit")
                }
                .accessibilityLabel("Edit workout")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            if let workout = viewModel.workout, workout.canEdit(currentUserId: currentUserId) {
                Menu {
                    Button(workout.isArchived ? "Restore workout" : "Archive workout", systemImage: "archivebox") {
                        Task {
                            if await viewModel.setArchived(!workout.isArchived, currentUserId: currentUserId) {
                                onArchiveChanged()
                            }
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("Workout options")
                .disabled(viewModel.archiveState.isLoading || viewModel.startState.isLoading)
            }
        }
    }

    private var startSessionButton: some View {
        Button(action: startSession) {
            Label(viewModel.startState.isLoading ? "Starting…" : "Start session", systemImage: "play.fill")
        }
        .buttonStyle(NeoGymPrimaryButtonStyle())
        .disabled(viewModel.startState.isLoading || viewModel.archiveState.isLoading)
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .idle:
            AppLoadingStateView(title: "Loading workout")
        case .loading where viewModel.workout == nil:
            AppLoadingStateView(title: "Loading workout")
        case let .failed(message, _) where viewModel.workout == nil:
            AppErrorStateView(title: "Couldn't load workout", message: message) {
                Task { await viewModel.load() }
            }
            .padding(NeoGymTheme.spacingMD)
            .cardSurface()
        default:
            if let workout = viewModel.workout {
                header(workout)
                if !workout.isArchived {
                    startSessionButton.padding(.top, NeoGymTheme.spacingMD)
                }
                if let error = viewModel.archiveState.errorMessage ?? viewModel.startState.errorMessage {
                    FeedbackBanner(message: error)
                        .padding(.top, NeoGymTheme.spacingXS)
                }
                if let bars = viewModel.insights?.volumeBars, !bars.isEmpty {
                    sectionTitle("Volume by session")
                    WorkoutVolumeBarsCard(bars: bars)
                }
                sectionTitle("Exercises")
                exercises(workout)
                if let description = workout.description?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !description.isEmpty {
                    sectionTitle("Notes")
                    WorkoutNotesCard(markdown: description)
                }
            }
        }
    }

    private func header(_ workout: WorkoutDetailModel) -> some View {
        VStack(alignment: .leading, spacing: NeoGymTheme.spacingXS) {
            Text(workout.name)
                .font(.title2.bold())
                .foregroundStyle(NeoGymTheme.text)
                .accessibilityAddTraits(.isHeader)
            if workout.isArchived || workout.isPublic || !workout.workoutLabels.isEmpty {
                FlowRow(spacing: 6) {
                    if workout.isArchived {
                        WorkoutTag(text: "Archived", isLabel: false)
                    }
                    if workout.isPublic {
                        WorkoutTag(text: "Public", isLabel: false)
                    }
                    ForEach(workout.workoutLabels) { label in
                        WorkoutTag(text: label.label.name, isLabel: true)
                    }
                }
            }
        }
        .padding(.horizontal, NeoGymTheme.spacingXXS)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.title3.bold())
            .foregroundStyle(NeoGymTheme.text)
            .padding(.horizontal, NeoGymTheme.spacingXXS)
            .padding(.top, NeoGymTheme.spacingLG)
            .padding(.bottom, NeoGymTheme.spacingXS)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private func exercises(_ workout: WorkoutDetailModel) -> some View {
        if workout.workoutExercises.isEmpty {
            AppEmptyStateView(
                title: "No exercises yet",
                message: "Edit this workout to add exercises.",
                systemImage: "dumbbell"
            )
        } else {
            VStack(spacing: 0) {
                ForEach(Array(workout.workoutExercises.enumerated()), id: \.element.id) { index, row in
                    if index > 0 { RowSeparator(leadingInset: 76) }
                    NavigationLink(value: TrainRoute.exerciseDetail(row.exercise.id)) {
                        WorkoutExerciseDetailRow(
                            row: row,
                            lastTopSet: viewModel.insights?.lastTopSetByExercise[row.exercise.id]
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .cardSurface()
        }
    }

    private func startSession() {
        Task {
            if let id = await viewModel.startSession() {
                onSessionStarted(id)
            }
        }
    }
}

private struct WorkoutExerciseDetailRow: View {
    let row: WorkoutExerciseRow
    let lastTopSet: String?

    var body: some View {
        HStack(spacing: NeoGymTheme.spacingSM) {
            ExerciseThumbnail(fileId: row.exercise.image1FileId)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.exercise.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(NeoGymTheme.text)
                    .multilineTextAlignment(.leading)
                Text(ExerciseFormatters.enumValue(row.exercise.primaryMuscleGroup))
                    .font(.footnote)
                    .foregroundStyle(NeoGymTheme.textSecondary)
            }
            Spacer(minLength: NeoGymTheme.spacingXS)
            if let lastTopSet {
                Text(lastTopSet)
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(NeoGymTheme.textSecondary)
                    .accessibilityLabel("Last top set \(lastTopSet)")
            }
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(NeoGymTheme.textTertiary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, NeoGymTheme.spacingMD)
        .padding(.vertical, 10)
        .frame(minHeight: 48)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// A workout label (accent soft) or the Public marker (neutral).
private struct WorkoutTag: View {
    let text: String
    let isLabel: Bool

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, NeoGymTheme.spacingXS)
            .padding(.vertical, 3)
            .foregroundStyle(isLabel ? NeoGymTheme.accentText : NeoGymTheme.textSecondary)
            .background(Capsule().fill(isLabel ? NeoGymTheme.accentSoft : NeoGymTheme.fill))
    }
}

/// Strength volume of the workout's latest sessions.
private struct WorkoutVolumeBarsCard: View {
    let bars: [WorkoutVolumeBar]

    var body: some View {
        TimeSeriesChartView(
            series: [TimeSeriesChartSeries(
                id: "volume", name: "Volume", color: NeoGymTheme.chart1, style: .bar, includesZero: true,
                points: bars.compactMap { bar in
                    bar.startedAtDate.map { TimeSeriesChartDataPoint(id: bar.id, date: $0, value: bar.volume) }
                },
                axisUnit: "kg", valueFormatter: { "\(MetricFormat.whole($0)) kg" }
            )],
            plotHeight: 144,
            allowsSeriesToggling: false,
            showsMiddleDate: false,
            showsSessionTime: true,
            accessibilityLabel: "Workout volume by session"
        )
        .padding(.horizontal, NeoGymTheme.spacingMD)
        .padding(.vertical, 14)
        .cardSurface()
    }
}

/// The workout's markdown description, collapsed to a few lines with Show all.
private struct WorkoutNotesCard: View {
    let markdown: String
    @State private var isExpanded = false

    private var blocks: [MarkdownBlock] { MarkdownRendering.parseBlocks(markdown) }
    private var isLong: Bool { blocks.count > 2 || markdown.count > 240 }

    var body: some View {
        VStack(alignment: .leading, spacing: NeoGymTheme.spacingXS) {
            VStack(alignment: .leading, spacing: NeoGymTheme.spacingXS) {
                ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                    blockView(block)
                }
            }
            .lineLimit(isExpanded || !isLong ? nil : 3)
            .frame(maxHeight: isExpanded || !isLong ? nil : 96, alignment: .top)
            .clipped()
            if isLong {
                Button(isExpanded ? "Show less" : "Show all") {
                    withAnimation(.easeInOut(duration: 0.2)) { isExpanded.toggle() }
                }
                .font(.subheadline)
                .foregroundStyle(NeoGymTheme.accentText)
                .frame(minHeight: 32)
            }
        }
        .padding(.horizontal, NeoGymTheme.spacingMD)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock) -> some View {
        switch block {
        case let .heading(_, text):
            Text(text)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(NeoGymTheme.text)
        case let .paragraph(text):
            Text(text)
                .font(.subheadline)
                .foregroundStyle(NeoGymTheme.text)
        case let .unorderedList(items):
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("•")
                    Text(item)
                }
                .font(.subheadline)
                .foregroundStyle(NeoGymTheme.text)
            }
        case let .orderedList(items):
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(index + 1).").monospacedDigit()
                    Text(item)
                }
                .font(.subheadline)
                .foregroundStyle(NeoGymTheme.text)
            }
        }
    }
}
