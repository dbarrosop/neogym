import Foundation

public protocol ExercisesRepositoryProtocol: Sendable {
    func editableExercise(id: String) async throws -> ExerciseEditorRecord?
    func createExercise(_ draft: ExerciseDraft) async throws -> String
    func updateExercise(_ draft: ExerciseDraft, original: ExerciseEditorRecord) async throws
    func deleteExercise(_ original: ExerciseEditorRecord) async throws
    func setExerciseArchived(id: String, archived: Bool) async throws
    func listExercises() async throws -> [ExerciseListItem]
    func exerciseListUpdates() -> AsyncThrowingStream<[ExerciseListItem], Error>
    func exerciseDetailUpdates(id: String) -> AsyncThrowingStream<ExerciseDetailModel?, Error>
    func exerciseDetail(id: String) async throws -> ExerciseDetailModel?
    func exercisePickerExercises() async throws -> [ExerciseListItem]
    /// Exercise ids from the user's most recent logged session rows, newest
    /// first (may repeat).
    func recentlyLoggedExerciseIds() async throws -> [String]
    func priorSessionsPerExercise(exerciseIds: [String]) async throws -> [ExercisePriorSessions]
    func startAdHocSession(exerciseId: String, startedAt: Date) async throws -> String
}

public extension ExercisesRepositoryProtocol {
    func editableExercise(id: String) async throws -> ExerciseEditorRecord? { throw ExerciseEditorError.readOnly }
    func createExercise(_ draft: ExerciseDraft) async throws -> String { throw ExerciseEditorError.readOnly }
    func updateExercise(_ draft: ExerciseDraft, original: ExerciseEditorRecord) async throws { throw ExerciseEditorError.readOnly }
    func deleteExercise(_ original: ExerciseEditorRecord) async throws { throw ExerciseEditorError.readOnly }
    func setExerciseArchived(id: String, archived: Bool) async throws { throw ExerciseEditorError.readOnly }

    func recentlyLoggedExerciseIds() async throws -> [String] { [] }

    func exerciseListUpdates() -> AsyncThrowingStream<[ExerciseListItem], Error> {
        singleValueUpdates { try await listExercises() }
    }

    func exerciseDetailUpdates(id: String) -> AsyncThrowingStream<ExerciseDetailModel?, Error> {
        singleValueUpdates { try await exerciseDetail(id: id) }
    }
}

public struct ExercisesRepository: ExercisesRepositoryProtocol {
    private let graphQL: any GraphQLServicing

    public init(graphQL: any GraphQLServicing) {
        self.graphQL = graphQL
    }

    public func listExercises() async throws -> [ExerciseListItem] {
        let data: ExercisesIndexData = try await graphQL.execute(
            query: Self.exercisesIndexQuery,
            operationName: "ExercisesIndex"
        )
        return data.exercises
    }

    public func exerciseListUpdates() -> AsyncThrowingStream<[ExerciseListItem], Error> {
        graphQL.cachedValues(
            ExercisesIndexData.self,
            query: Self.exercisesIndexQuery,
            operationName: "ExercisesIndex",
            namespace: "exercises",
            tags: ["exercises"],
            transform: \ExercisesIndexData.exercises
        )
    }

    public func exerciseDetailUpdates(id: String) -> AsyncThrowingStream<ExerciseDetailModel?, Error> {
        graphQL.cachedValues(
            ExerciseDetailData.self,
            query: Self.exerciseDetailQuery,
            variables: ["id": GraphQLScalars.uuid(id)],
            operationName: "ExerciseDetail",
            namespace: "exercises",
            tags: ["exercises"],
            transform: \ExerciseDetailData.exercise
        )
    }

    public func exerciseDetail(id: String) async throws -> ExerciseDetailModel? {
        let data: ExerciseDetailData = try await graphQL.execute(
            query: Self.exerciseDetailQuery,
            variables: ["id": GraphQLScalars.uuid(id)],
            operationName: "ExerciseDetail"
        )
        return data.exercise
    }

    public func recentlyLoggedExerciseIds() async throws -> [String] {
        let data: RecentlyLoggedExercisesData = try await graphQL.execute(
            query: Self.recentlyLoggedExercisesQuery,
            operationName: "RecentlyLoggedExercises"
        )
        return data.workoutSessionExercises.map(\.exerciseId)
    }

    public func exercisePickerExercises() async throws -> [ExerciseListItem] {
        let data: ExercisePickerExercisesData = try await graphQL.execute(
            query: Self.exercisePickerExercisesQuery,
            operationName: "ExercisePickerExercises"
        )
        return data.exercises
    }

    public func priorSessionsPerExercise(exerciseIds: [String]) async throws -> [ExercisePriorSessions] {
        let data: PriorSessionsPerExerciseData = try await graphQL.execute(
            query: Self.priorSessionsPerExerciseQuery,
            variables: ["exerciseIds": .array(exerciseIds.map(GraphQLScalars.uuid))],
            operationName: "PriorSessionsPerExercise"
        )
        return data.exercises
    }

    public func startAdHocSession(exerciseId: String, startedAt: Date) async throws -> String {
        let object: JSONValue = .object([
            "workoutId": .null,
            "startedAt": GraphQLScalars.timestamptz(startedAt),
            "workoutSessionExercises": .object([
                "data": .array([
                    .object([
                        "exerciseId": GraphQLScalars.uuid(exerciseId),
                        "position": .number(0)
                    ])
                ])
            ])
        ])
        let data: StartSessionData = try await graphQL.execute(
            query: Self.startSessionMutation,
            variables: ["obj": object],
            operationName: "StartSession"
        )
        guard let id = data.insertWorkoutSession?.id else {
            throw GraphQLDomainError.missingData(operationName: "StartSession")
        }
        return id
    }
}

public struct ExercisePriorSessions: Decodable, Identifiable, Sendable, Equatable {
    public let id: String
    public let workoutSessionExercises: [ExerciseHistoryEntry]

    public init(id: String, workoutSessionExercises: [ExerciseHistoryEntry]) {
        self.id = id
        self.workoutSessionExercises = workoutSessionExercises
    }
}

private struct ExercisesIndexData: Decodable, Sendable {
    let exercises: [ExerciseListItem]
}

private struct ExerciseDetailData: Decodable, Sendable {
    let exercise: ExerciseDetailModel?
}

private struct ExercisePickerExercisesData: Decodable, Sendable {
    let exercises: [ExerciseListItem]
}

private struct RecentlyLoggedExercisesData: Decodable, Sendable {
    struct Row: Decodable, Sendable {
        let exerciseId: String
    }

    let workoutSessionExercises: [Row]
}

private struct PriorSessionsPerExerciseData: Decodable, Sendable {
    let exercises: [ExercisePriorSessions]
}

private struct StartSessionData: Decodable, Sendable {
    let insertWorkoutSession: InsertWorkoutSessionPayload?
}

private struct InsertWorkoutSessionPayload: Decodable, Sendable {
    let id: String
}

public extension ExercisesRepository {
    static let exercisesIndexQuery = """
    query ExercisesIndex {
      exercises(order_by: { name: asc }) {
        id
        name
        strength { doubleWeight }
        primaryMuscleGroup
        category
        equipment
        level
        isPublic
        archived
        secondaryMuscleGroups { muscleGroup }
        image1FileId
      }
    }
    """

    static let exerciseDetailQuery = """
    query ExerciseDetail($id: uuid!) {
      exercise(id: $id) {
        id
        name
        instructions
        image1FileId
        image2FileId
        level
        category
        kind
        equipment
        primaryMuscleGroup
        isPublic
        archived
        strength {
          doubleWeight
          force
          mechanic
        }
        cardio { metricsSchema }
        secondaryMuscleGroups { muscleGroup }
        workoutSessionExercises {
          id
          workoutSession {
            id
            startedAt
            workout { id name }
          }
          workoutSessionStrengthSets(order_by: { setNumber: asc }) {
            id
            setNumber
            reps
            weight
          }
          workoutSessionCardioEntries(order_by: { entryNumber: asc }) {
            id
            entryNumber
            metrics
          }
        }
      }
    }
    """

    /// Logged rows only (sets or entries), so empty plan rows don't count.
    static let recentlyLoggedExercisesQuery = """
    query RecentlyLoggedExercises {
      workoutSessionExercises(
        order_by: [{ workoutSession: { startedAt: desc } }, { position: asc }]
        limit: 60
        where: { _or: [{ workoutSessionStrengthSets: {} }, { workoutSessionCardioEntries: {} }] }
      ) {
        exerciseId
      }
    }
    """

    static let exercisePickerExercisesQuery = """
    query ExercisePickerExercises {
      exercises(where: { archived: { _eq: false } }, order_by: { name: asc }) {
        id
        name
        strength { doubleWeight }
        primaryMuscleGroup
        category
        equipment
        level
        isPublic
        archived
        secondaryMuscleGroups { muscleGroup }
        image1FileId
      }
    }
    """

    static let priorSessionsPerExerciseQuery = """
    query PriorSessionsPerExercise($exerciseIds: [uuid!]!) {
      exercises(where: { id: { _in: $exerciseIds } }, order_by: { name: asc }) {
        id
        workoutSessionExercises(order_by: { workoutSession: { startedAt: desc } }) {
          id
          workoutSession {
            id
            startedAt
            workout { id name }
          }
          workoutSessionStrengthSets(order_by: { setNumber: asc }) {
            id
            setNumber
            reps
            weight
          }
          workoutSessionCardioEntries(order_by: { entryNumber: asc }) {
            id
            entryNumber
            metrics
          }
        }
      }
    }
    """

    static let startSessionMutation = """
    mutation StartSession($obj: workoutSessions_insert_input!) {
      insertWorkoutSession(object: $obj) {
        id
      }
    }
    """
}

// Like other training writers, these mutations go through the SDK network-only
// path. Browsing streams revalidate against the backend after the shell reloads.
extension ExercisesRepository {
    public func editableExercise(id: String) async throws -> ExerciseEditorRecord? {
        let data: EditExerciseData = try await graphQL.execute(
            query: Self.editExerciseQuery,
            variables: ["id": GraphQLScalars.uuid(id)],
            operationName: "EditExercise"
        )
        return data.exercise
    }

    public func createExercise(_ draft: ExerciseDraft) async throws -> String {
        let data: CreateExerciseData
        do {
            data = try await graphQL.execute(
                query: Self.createExerciseMutation,
                variables: ["object": try draft.insertInput()],
                operationName: "CreateExercise"
            )
        } catch {
            throw Self.exerciseSaveError(error)
        }
        guard let id = data.insertExercise?.id else { throw ExerciseEditorError.saveFailed }
        return id
    }

    public func updateExercise(_ draft: ExerciseDraft, original: ExerciseEditorRecord) async throws {
        let data: SaveExerciseData
        do {
            data = try await graphQL.execute(
                query: Self.saveExerciseMutation,
                variables: try draft.updateVariables(original: original),
                operationName: "SaveExercise"
            )
        } catch {
            throw Self.exerciseSaveError(error)
        }
        guard data.updateExercise?.id == original.id,
              draft.isCardio || data.updateExerciseStrength?.exerciseId == original.id else {
            throw ExerciseEditorError.saveFailed
        }
    }

    private static func exerciseSaveError(_ error: Error) -> Error {
        let constraint = "exercises_user_name_uq"
        if case let .graphQLErrors(details) = GraphQLDomainError.map(error),
           details.contains(where: { $0.constraintName == constraint || $0.message.contains(constraint) }) {
            return ExerciseEditorError.duplicateName
        }
        return error
    }

    public func setExerciseArchived(id: String, archived: Bool) async throws {
        let data: ArchiveExerciseData = try await graphQL.execute(
            query: Self.setExerciseArchivedMutation,
            variables: ["id": GraphQLScalars.uuid(id), "archived": .bool(archived)],
            operationName: "SetExerciseArchived"
        )
        guard data.updateExercise?.id == id, data.updateExercise?.archived == archived else {
            throw ExerciseEditorError.saveFailed
        }
    }

    static let setExerciseArchivedMutation = """
    mutation SetExerciseArchived($id: uuid!, $archived: Boolean!) {
      updateExercise(pk_columns: { id: $id }, _set: { archived: $archived }) { id archived }
    }
    """

    public func deleteExercise(_ original: ExerciseEditorRecord) async throws {
        if let blocked = original.deleteBlockedReason { throw blocked }
        let links = original.workoutExercises.map { GraphQLScalars.uuid($0.id) }
        let data: DeleteExerciseData
        do {
            // Only remove the links covered by the confirmation. The foreign keys
            // roll the transaction back if another workout or session now uses it.
            data = try await graphQL.execute(
                query: Self.deleteExerciseMutation,
                variables: ["id": GraphQLScalars.uuid(original.id), "links": .array(links), "hasLinks": .bool(!links.isEmpty)],
                operationName: "DeleteExercise"
            )
        } catch where !GraphQLDomainError.isCancellation(error) {
            throw ExerciseEditorError.deleteFailed
        }
        guard data.deleteExercise?.id == original.id else { throw ExerciseEditorError.deleteFailed }
    }

    static let deleteExerciseMutation = """
    mutation DeleteExercise($id: uuid!, $links: [uuid!]!, $hasLinks: Boolean!) {
      deleteWorkoutExercises(where: { exerciseId: { _eq: $id }, id: { _in: $links } }) @include(if: $hasLinks) {
        affected_rows
      }
      deleteExercise(id: $id) { id }
    }
    """

    static let editExerciseQuery = """
    query EditExercise($id: uuid!) {
      exercise(id: $id) {
        id userId isPublic archived name image1FileId image2FileId primaryMuscleGroup category equipment level instructions
        strength { doubleWeight force mechanic }
        secondaryMuscleGroups { muscleGroup }
        workoutExercises { id workout { id userId isPublic } }
        workoutSessionExercises(limit: 1) { id }
      }
    }
    """

    static let createExerciseMutation = """
    mutation CreateExercise($object: exercises_insert_input!) {
      insertExercise(object: $object) { id }
    }
    """

    static let saveExerciseMutation = """
    mutation SaveExercise(
      $id: uuid!
      $set: exercises_set_input!
      $strength: exercisesStrength_set_input!
      $isStrength: Boolean!
      $removed: [muscleGroups_enum!]!
      $hasRemoved: Boolean!
      $added: [exerciseSecondaryMuscleGroups_insert_input!]!
      $hasAdded: Boolean!
    ) {
      updateExercise(pk_columns: { id: $id }, _set: $set) { id }
      updateExerciseStrength(pk_columns: { exerciseId: $id }, _set: $strength) @include(if: $isStrength) {
        exerciseId
      }
      deleteExerciseSecondaryMuscleGroups(where: { exerciseId: { _eq: $id }, muscleGroup: { _in: $removed } }) @include(if: $hasRemoved) {
        affected_rows
      }
      insertExerciseSecondaryMuscleGroups(objects: $added) @include(if: $hasAdded) {
        affected_rows
      }
    }
    """
}

private struct EditExerciseData: Decodable, Sendable {
    let exercise: ExerciseEditorRecord?
}

private struct CreateExerciseData: Decodable, Sendable {
    let insertExercise: ExerciseMutationID?
}

private struct SaveExerciseData: Decodable, Sendable {
    struct Strength: Decodable, Sendable { let exerciseId: String }
    let updateExercise: ExerciseMutationID?
    let updateExerciseStrength: Strength?
}

private struct ArchiveExerciseData: Decodable, Sendable {
    struct Updated: Decodable, Sendable { let id: String; let archived: Bool }
    let updateExercise: Updated?
}

private struct DeleteExerciseData: Decodable, Sendable {
    let deleteExercise: ExerciseMutationID?
}

private struct ExerciseMutationID: Decodable, Sendable { let id: String }
