import NeoGymKit
import SwiftUI

/// Train tab: Sessions · Workouts · Exercises. Opening the tab (and pulling to
/// refresh Sessions) also runs the read-only Apple Health workout import.
struct TrainNavigationView: View {
    let workoutsRepository: any WorkoutsRepositoryProtocol
    let healthWorkoutRepository: (any HealthWorkoutStoring)?
    let healthWorkoutImporter: (any HealthWorkoutImporting)?
    let sessionsRepository: any SessionsRepositoryProtocol
    let exercisesRepository: any ExercisesRepositoryProtocol
    let storageBaseURL: URL
    let currentUserId: String?
    let isSelected: Bool
    @Binding var path: [TrainRoute]
    @Binding var section: TrainSection
    let restTimer: RestTimerController
    let manualRestSessionId: String?
    let onTrainingMutated: () -> Void

    @State private var reloadToken = 0
    @State private var exerciseReloadToken = 0
    @StateObject private var healthWorkoutSync = HealthWorkoutSyncModel()

    var body: some View {
        NavigationStack(path: $path) {
            sectionContent
                .environment(\.areaSectionHeader, AnyView(header))
                .areaRoot(title: "Train")
                .toolbar { primaryAction }
                .navigationDestination(for: TrainRoute.self) { route in
                    routeDestination(for: route)
                        .screenBackground()
                }
        }
        .task(id: isSelected) {
            if isSelected { await syncHealthWorkouts() }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: NeoGymTheme.spacingSM) {
            AreaSectionPicker(label: "Train sections", selection: $section)
            if section == .sessions {
                healthWorkoutStatus
            }
        }
    }

    @ViewBuilder
    private var sectionContent: some View {
        switch section {
        case .sessions:
            SessionsListView(
                sessionsRepository: sessionsRepository,
                reloadToken: reloadToken,
                onRefresh: { await syncHealthWorkouts(waitForCurrent: true) },
                onBrowseWorkouts: { section = .workouts }
            )
        case .workouts:
            WorkoutsListView(
                workoutsRepository: workoutsRepository,
                reloadToken: reloadToken,
                currentUserId: currentUserId,
                onSessionStarted: openSession,
                onEdit: { path.append(.workoutEdit($0)) }
            )
        case .exercises:
            ExercisesListView(repository: exercisesRepository, reloadToken: reloadToken)
        }
    }

    @ToolbarContentBuilder
    private var primaryAction: some ToolbarContent {
        switch section {
        case .sessions:
            AreaPrimaryAction(title: "Start session") { section = .workouts }
        case .workouts:
            AreaPrimaryAction(title: "New workout") { path.append(.workoutCreate) }
        case .exercises:
            if currentUserId != nil {
                AreaPrimaryAction(title: "New exercise") { path.append(.exerciseCreate) }
            }
        }
    }

    @ViewBuilder
    private var healthWorkoutStatus: some View {
        switch healthWorkoutSync.state {
        case .loading:
            HealthSyncStatusRow(title: "Apple Health", detail: "Syncing workouts…", isSyncing: true)
        case let .loaded(summary):
            HealthSyncStatusRow(
                title: "Apple Health",
                detail: summary.importedOrUpdated > 0 || summary.deleted > 0
                    ? "Workouts synced: \(summary.importedOrUpdated) saved, \(summary.deleted) removed"
                    : "Workouts checked · no changes"
            )
        case let .failed(message, _):
            FeedbackBanner(message: message)
        case .idle:
            EmptyView()
        }
    }

    private func syncHealthWorkouts(waitForCurrent: Bool = false) async {
        guard let currentUserId, let healthWorkoutImporter, let healthWorkoutRepository else { return }
        await healthWorkoutSync.sync(
            userId: currentUserId,
            importer: healthWorkoutImporter,
            repository: healthWorkoutRepository,
            waitForCurrent: waitForCurrent
        )
    }

    @ViewBuilder
    private func routeDestination(for route: TrainRoute) -> some View {
        switch route {
        case let .sessionDetail(sessionId):
            SessionDetailView(
                sessionId: sessionId,
                sessionsRepository: sessionsRepository,
                exercisesRepository: exercisesRepository,
                storageBaseURL: storageBaseURL,
                restTimer: restTimer,
                showsManualRestStart: sessionId == manualRestSessionId,
                onOpenExercise: { path.append(.exerciseDetail($0)) },
                onDeleted: closeStartedSession,
                onMutated: invalidateLists
            )
        case let .workoutDetail(workoutId):
            WorkoutDetailView(
                workoutId: workoutId,
                workoutsRepository: workoutsRepository,
                exercisesRepository: exercisesRepository,
                currentUserId: currentUserId,
                onSessionStarted: openSession,
                onDeleted: {
                    path.finishRoute(route)
                    invalidateLists()
                },
                onArchiveChanged: { reloadToken += 1 }
            )
        case let .workoutEdit(workoutId):
            WorkoutEditView(
                workoutId: workoutId,
                workoutsRepository: workoutsRepository,
                exercisesRepository: exercisesRepository,
                currentUserId: currentUserId,
                onSaved: invalidateLists,
                onDeleted: {
                    path.finishRoute(route)
                    invalidateLists()
                }
            )
        case .workoutCreate:
            WorkoutCreateView(
                workoutsRepository: workoutsRepository,
                exercisesRepository: exercisesRepository,
                onFinished: invalidateLists
            )
        case let .exerciseDetail(exerciseId):
            ExerciseDetailView(
                exerciseId: exerciseId,
                repository: exercisesRepository,
                storageBaseURL: storageBaseURL,
                reloadToken: exerciseReloadToken,
                onEdit: { path.append(.exerciseEdit(exerciseId)) },
                onSessionStarted: openSession
            )
        case .exerciseCreate:
            exerciseEditor(route: route, exerciseId: nil)
        case let .exerciseEdit(exerciseId):
            exerciseEditor(route: route, exerciseId: exerciseId)
        }
    }

    @ViewBuilder
    private func exerciseEditor(route: TrainRoute, exerciseId: String?) -> some View {
        if let currentUserId {
            ExerciseEditorView(
                exerciseId: exerciseId,
                userId: currentUserId,
                repository: exercisesRepository,
                onSaved: { id in
                    path.finishRoute(route, replacingWith: exerciseId == nil ? .exerciseDetail(id) : nil)
                    exerciseReloadToken += 1
                    invalidateLists()
                },
                onDeleted: { id in
                    path.removeAll { $0 == .exerciseEdit(id) || $0 == .exerciseDetail(id) }
                    invalidateLists()
                },
                onExerciseChanged: {
                    exerciseReloadToken += 1
                    invalidateLists()
                },
                onCancel: { path.finishRoute(route) }
            )
        }
    }

    private func openSession(_ sessionId: String) {
        guard let sessionIdToOpen = WorkoutSessionRouteMapping.sessionIdToOpen(from: sessionId) else { return }
        path = WorkoutSessionRouteMapping.pathAfterOpeningSession(
            sessionIdToOpen,
            currentPath: path,
            makeRoute: TrainRoute.sessionDetail
        )
        invalidateLists()
    }

    private func closeStartedSession() {
        path = WorkoutSessionRouteMapping.pathAfterClosingStartedSession(
            currentPath: path,
            isSessionDetailRoute: { $0.sessionId != nil }
        )
        invalidateLists()
    }

    private func invalidateLists() {
        reloadToken += 1
        onTrainingMutated()
    }
}

/// Read-only Apple Health sync status, shown where imports run.
struct HealthSyncStatusRow: View {
    let title: String
    let detail: String
    var isSyncing = false

    var body: some View {
        HStack(spacing: NeoGymTheme.spacingSM) {
            Image(systemName: "heart.fill")
                .font(.body)
                .foregroundStyle(NeoGymTheme.health)
                .frame(width: 36, height: 36)
                .background(Circle().fill(NeoGymTheme.fill))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(NeoGymTheme.text)
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(NeoGymTheme.textSecondary)
            }
            Spacer(minLength: 0)
            if isSyncing {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, NeoGymTheme.spacingMD)
        .padding(.vertical, NeoGymTheme.spacingSM)
        .frame(minHeight: 52)
        .cardSurface()
        .accessibilityElement(children: .combine)
    }
}
