import Foundation
import XCTest
@testable import NeoGymKit

final class ExerciseEditorTests: XCTestCase {
    func testCreateUsesOneNestedMutationWithoutOwnershipFieldsOrEmptyMappings() async throws {
        let fake = FakeGraphQLService(replies: [.json(.object(["insertExercise": .object(["id": .string("new")])]))])
        let repository = ExercisesRepository(graphQL: fake)
        var draft = makeDraft()
        draft.doubleWeight = true
        let id = try await repository.createExercise(draft)
        XCTAssertEqual(id, "new")
        let requests = await fake.requestsSnapshot()
        let request = try XCTUnwrap(requests.first)
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(request.operationName, "CreateExercise")
        XCTAssertEqual(request.variables?["object"], .object([
            "name": .string("Belt squat"), "primaryMuscleGroup": .string("quadriceps"),
            "category": .string("strength"), "equipment": .null, "level": .null,
            "instructions": .array([.string("Brace."), .string("Squat.")]),
            "strength": .object(["data": .object(["doubleWeight": .bool(true), "force": .null, "mechanic": .null])])
        ]))
        XCTAssertThrowsError(try ExerciseDraft().insertInput())
    }

    func testPresetsCreateCardioSidecarWithoutStrengthOrDuplicateTargets() throws {
        var draft = makeDraft()
        draft.category = "cardio"
        draft.secondaryMuscles = [draft.primaryMuscleGroup, "glutes"]
        for (preset, property): (CardioExercisePreset, String) in [(.distance, "distance_km"), (.stairs, "floors"), (.intervals, "rounds")] {
            draft.cardioPreset = preset
            let object = try XCTUnwrap(draft.insertInput().objectValue)
            XCTAssertNil(object["strength"])
            let schema = object["cardio"]?.objectValue?["data"]?.objectValue?["metricsSchema"]
            XCTAssertEqual(schema?.objectValue?["required"], .array([.string("duration_s")]))
            XCTAssertNotNil(schema?.objectValue?["properties"]?.objectValue?[property])
            XCTAssertEqual(object["secondaryMuscleGroups"], .object(["data": .array([.object(["muscleGroup": .string("glutes")])])]))
        }
    }

    func testEditFetchesBaselineAndSendsStrengthAndOnlyChangedMappingsInOneRequest() async throws {
        let fake = FakeGraphQLService(replies: [
            .json(.object(["exercise": .object(record())])),
            .json(.object([
                "updateExercise": .object(["id": .string("exercise")]),
                "updateExerciseStrength": .object(["exerciseId": .string("exercise")])
            ]))
        ])
        let repository = ExercisesRepository(graphQL: fake)
        let loaded = try await repository.editableExercise(id: "exercise")
        let original = try XCTUnwrap(loaded)
        XCTAssertTrue(original.isOwned(by: "owner"))
        XCTAssertFalse(original.isOwned(by: "other"))
        var draft = original.draft
        draft.secondaryMuscles = ["hamstrings", "glutes"]
        draft.category = "powerlifting"
        try await repository.updateExercise(draft, original: original)
        let requests = await fake.requestsSnapshot()
        XCTAssertEqual(requests.map(\.operationName), ["EditExercise", "SaveExercise"])
        XCTAssertTrue(requests[0].query.contains("workoutSessionExercises(limit: 1)"))
        XCTAssertFalse(requests[0].query.contains("workoutSessionStrengthSets"))
        let variables = requests[1].variables
        XCTAssertEqual(variables?["isStrength"], .bool(true))
        XCTAssertEqual(variables?["removed"], .array([.string("lower_back")]))
        XCTAssertEqual(variables?["added"], .array([.object(["exerciseId": .string("exercise"), "muscleGroup": .string("hamstrings")])]))
        XCTAssertEqual(variables?["set"]?.objectValue?["instructions"], record()["instructions"])
    }

    func testEditLeavesCardioSchemaAloneAndRejectsKindChangesAndPublicExercises() throws {
        let cardio = try decode(record(category: "cardio"))
        var draft = cardio.draft
        draft.cardioPreset = .intervals
        let variables = try draft.updateVariables(original: cardio)
        XCTAssertEqual(variables["isStrength"], .bool(false))
        XCTAssertNil(variables["set"]?.objectValue?["metricsSchema"])
        draft.category = "strength"
        XCTAssertThrowsError(try draft.updateVariables(original: cardio)) { error in
            XCTAssertEqual(error as? ExerciseEditorError, .kindChanged)
        }
        let builtIn = try decode(record(isPublic: true))
        XCTAssertFalse(builtIn.isOwned(by: "owner"))
        XCTAssertThrowsError(try builtIn.draft.updateVariables(original: builtIn)) { error in
            XCTAssertEqual(error as? ExerciseEditorError, .readOnly)
        }
    }

    func testStrengthEditRequiresCategoryAndDefaultsAnAbsentCategory() throws {
        var originalFields = record()
        originalFields["category"] = .null
        let original = try decode(originalFields)
        var draft = original.draft
        XCTAssertTrue(draft.canSave)
        XCTAssertEqual(try draft.updateVariables(original: original)["set"]?.objectValue?["category"], .string("strength"))
        draft.category = ""
        XCTAssertFalse(draft.canSave)
        XCTAssertThrowsError(try draft.updateVariables(original: original)) { error in
            XCTAssertEqual(error as? ExerciseEditorError, .invalidCategory)
        }
    }

    func testLiveCreateAndEditMapOnlyTheDuplicateNameConstraint() async throws {
        let reportedName = GraphQLDomainError.graphQLErrors([.init(
            message: "duplicate key violates unique constraint \"exercises_user_name_uq\""
        )])
        let structuredName = GraphQLDomainError.graphQLErrors([.init(
            message: "Uniqueness violation", constraintName: "exercises_user_name_uq"
        )])
        let otherError = GraphQLDomainError.graphQLErrors([.init(message: "Unrelated GraphQL error")])
        let fake = FakeGraphQLService(replies: [.failure(reportedName), .failure(structuredName), .failure(otherError)])
        let repository = ExercisesRepository(graphQL: fake)
        let original = try decode(record())
        do {
            _ = try await repository.createExercise(makeDraft())
            XCTFail("Expected duplicate-name error")
        } catch { XCTAssertEqual(error as? ExerciseEditorError, .duplicateName) }
        do {
            try await repository.updateExercise(original.draft, original: original)
            XCTFail("Expected duplicate-name error")
        } catch { XCTAssertEqual(error as? ExerciseEditorError, .duplicateName) }
        do {
            try await repository.updateExercise(original.draft, original: original)
            XCTFail("Expected unrelated error to pass through")
        } catch { XCTAssertEqual(error as? GraphQLDomainError, otherError) }
        let requests = await fake.requestsSnapshot()
        XCTAssertEqual(requests.map(\.operationName), ["CreateExercise", "SaveExercise", "SaveExercise"])
    }

    func testLiveDeleteSendsOnlyConfirmedLinksAndMapsMutationFailure() async throws {
        let deleted: FakeGraphQLReply = .json(.object(["deleteExercise": .object(["id": .string("exercise")])]))
        let fake = FakeGraphQLService(replies: [deleted, deleted, .failure(GraphQLDomainError.graphQLErrors([
            .init(message: "Foreign key violation")
        ]))])
        let repository = ExercisesRepository(graphQL: fake)
        var linked = record()
        linked["workoutExercises"] = .array([workoutLink("one"), workoutLink("two")])
        try await repository.deleteExercise(decode(linked))
        try await repository.deleteExercise(decode(record()))
        do {
            try await repository.deleteExercise(decode(linked))
            XCTFail("Expected delete failure")
        } catch { XCTAssertEqual(error as? ExerciseEditorError, .deleteFailed) }
        let requests = await fake.requestsSnapshot()
        XCTAssertEqual(requests.map(\.operationName), ["DeleteExercise", "DeleteExercise", "DeleteExercise"])
        XCTAssertEqual(requests[0].variables, ["id": .string("exercise"), "links": .array([.string("one"), .string("two")]), "hasLinks": .bool(true)])
        XCTAssertEqual(requests[1].variables, ["id": .string("exercise"), "links": .array([]), "hasLinks": .bool(false)])
        XCTAssertTrue(requests[0].query.contains("@include(if: $hasLinks)"))
    }

    func testLiveDeleteBlocksSessionAndOtherOwnersBeforeSendingRequest() async throws {
        let fake = FakeGraphQLService()
        let repository = ExercisesRepository(graphQL: fake)
        let cases: [(String, JSONValue, ExerciseEditorError)] = [
            ("workoutSessionExercises", .object(["id": .string("session-link")]), .usedInSession),
            ("workoutExercises", workoutLink("other-link", owner: "other"), .usedInOtherWorkout)
        ]
        for (relationship, link, expected) in cases {
            var fields = record()
            fields[relationship] = .array([link])
            do {
                try await repository.deleteExercise(decode(fields))
                XCTFail("Expected delete to be blocked")
            } catch { XCTAssertEqual(error as? ExerciseEditorError, expected) }
        }
        let requests = await fake.requestsSnapshot()
        XCTAssertTrue(requests.isEmpty)
    }

    func testLiveArchiveChecksResponseAndPickerRequestsActiveExercises() async throws {
        let updated: FakeGraphQLReply = .json(.object(["updateExercise": .object(["id": .string("exercise"), "archived": .bool(true)])]))
        let fake = FakeGraphQLService(replies: [updated, updated, .json(.object(["exercises": .array([])]))])
        let repository = ExercisesRepository(graphQL: fake)
        try await repository.setExerciseArchived(id: "exercise", archived: true)
        do {
            try await repository.setExerciseArchived(id: "exercise", archived: false)
            XCTFail("The returned archive flag didn't match the request")
        } catch { XCTAssertEqual(error as? ExerciseEditorError, .saveFailed) }
        _ = try await repository.exercisePickerExercises()
        let requests = await fake.requestsSnapshot()
        XCTAssertEqual(requests.map(\.operationName), ["SetExerciseArchived", "SetExerciseArchived", "ExercisePickerExercises"])
        XCTAssertEqual(requests[0].variables, ["id": .string("exercise"), "archived": .bool(true)])
        XCTAssertEqual(requests[1].variables, ["id": .string("exercise"), "archived": .bool(false)])
        XCTAssertTrue(requests[2].query.contains("archived: { _eq: false }"))
    }

    private func workoutLink(_ id: String, owner: String = "owner") -> JSONValue {
        .object(["id": .string(id), "workout": .object([
            "id": .string("workout-\(id)"), "userId": .string(owner), "isPublic": .bool(false)
        ])])
    }

    func testDemoCreatesEditsAndPersistsPrivateExerciseWithoutChangingHistoryOrCardioSchema() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("state.json")
        let now = Date(timeIntervalSince1970: 1_736_937_660)
        let store = try DemoStore(fileURL: url, now: now)
        let repo = DemoExercisesRepository(store: store)
        var draft = makeDraft()
        draft.category = "cardio"
        let id = try await repo.createExercise(draft)
        let loaded = try await repo.editableExercise(id: id)
        let original = try XCTUnwrap(loaded)
        let initialDetail = try await repo.exerciseDetail(id: id)
        let sessionId = try await repo.startAdHocSession(exerciseId: id, startedAt: now)
        let sessions = DemoSessionsRepository(store: store)
        let session = try await sessions.sessionDetail(id: sessionId)
        let parentId = try XCTUnwrap(session?.workoutSessionExercises.first?.id)
        _ = try await sessions.addCardioEntry(workoutSessionExerciseId: parentId, entryNumber: 1, metrics: ["duration_s": 60])
        draft.name = "Hill repeats"
        draft.cardioPreset = .stairs
        draft.secondaryMuscles = ["calves"]
        try await repo.updateExercise(draft, original: original)
        let reloaded = DemoExercisesRepository(store: try DemoStore(fileURL: url, now: now))
        let detail = try await reloaded.exerciseDetail(id: id)
        let picker = try await reloaded.exercisePickerExercises()
        XCTAssertTrue(original.isOwned(by: DemoStore.userId))
        XCTAssertTrue(picker.contains { $0.id == id && $0.name == "Hill repeats" })
        XCTAssertEqual(detail?.cardio, initialDetail?.cardio)
        XCTAssertEqual(detail?.secondaryMuscleGroups.map(\.muscleGroup), ["calves"])
        XCTAssertEqual(detail?.workoutSessionExercises.count, 1)
    }

    func testDemoDeletionOnlyUnlinksConfirmedWorkoutRowsAndPreservesSessions() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("state.json")
        let now = Date(timeIntervalSince1970: 1_736_937_660)
        let store = try DemoStore(fileURL: url, now: now)
        let exercises = DemoExercisesRepository(store: store)
        let workouts = DemoWorkoutsRepository(store: store)
        let exerciseId = try await exercises.createExercise(makeDraft())
        let initial = try await exercises.editableExercise(id: exerciseId)
        let confirmedBeforeLink = try XCTUnwrap(initial)
        let workoutId = try await workouts.createWorkout(WorkoutFormValues(
            name: "Belt squat practice", description: "",
            exercises: [WorkoutFormExerciseRow(
                rowId: "belt-squat", exerciseId: exerciseId, name: "Belt squat",
                primaryMuscleGroup: "quadriceps", doubleWeight: false
            )], labels: []
        ))
        do {
            try await exercises.deleteExercise(confirmedBeforeLink)
            XCTFail("The new workout wasn't confirmed")
        } catch { XCTAssertEqual(error as? ExerciseEditorError, .deleteFailed) }
        let loaded = try await exercises.editableExercise(id: exerciseId)
        let confirmed = try XCTUnwrap(loaded)
        XCTAssertTrue(confirmed.deleteDescription.contains("1 of your workouts"))
        try await exercises.deleteExercise(confirmed)
        let detail = try await workouts.workoutDetail(id: workoutId)
        XCTAssertEqual(detail?.workoutExercises.count, 0)
        let deleted = try await exercises.exerciseDetail(id: exerciseId)
        XCTAssertNil(deleted)

        let usedId = try await exercises.createExercise(makeDraft())
        let beforeSession = try await exercises.editableExercise(id: usedId)
        let sessionId = try await exercises.startAdHocSession(exerciseId: usedId, startedAt: now)
        do {
            try await exercises.deleteExercise(XCTUnwrap(beforeSession))
            XCTFail("Deleting a referenced exercise must fail")
        } catch { XCTAssertEqual(error as? ExerciseEditorError, .usedInSession) }
        try await exercises.setExerciseArchived(id: usedId, archived: true)
        let archivedCatalog = try await exercises.listExercises()
        let archivedPicker = try await exercises.exercisePickerExercises()
        XCTAssertTrue(archivedCatalog.contains { $0.id == usedId && $0.isArchived })
        XCTAssertFalse(archivedPicker.contains { $0.id == usedId })
        do {
            _ = try await exercises.startAdHocSession(exerciseId: usedId, startedAt: now)
            XCTFail("An archived exercise cannot start an ad-hoc session")
        } catch { XCTAssertTrue(error.localizedDescription.contains("Restore this exercise")) }
        try await exercises.setExerciseArchived(id: usedId, archived: false)
        let restoredPicker = try await exercises.exercisePickerExercises()
        XCTAssertTrue(restoredPicker.contains { $0.id == usedId })
        let session = try await DemoSessionsRepository(store: store).sessionDetail(id: sessionId)
        XCTAssertEqual(session?.workoutSessionExercises.count, 1)
    }

    private func makeDraft() -> ExerciseDraft {
        var draft = ExerciseDraft()
        draft.name = "  Belt squat  "
        draft.primaryMuscleGroup = "quadriceps"
        draft.instructions = " Brace.\n\n Squat. "
        return draft
    }

    private func record(category: String = "strength", isPublic: Bool = false) -> [String: JSONValue] {
        [
            "id": .string("exercise"), "userId": .string("owner"), "isPublic": .bool(isPublic),
            "name": .string("Belt squat"), "primaryMuscleGroup": .string("quadriceps"),
            "category": .string(category), "instructions": .array([.string("Brace.\nSquat.")]),
            "workoutExercises": .array([]), "workoutSessionExercises": .array([]),
            "secondaryMuscleGroups": .array([.object(["muscleGroup": .string("glutes")]), .object(["muscleGroup": .string("lower_back")])])
        ]
    }

    private func decode(_ record: [String: JSONValue]) throws -> ExerciseEditorRecord {
        try JSONDecoder().decode(ExerciseEditorRecord.self, from: JSONEncoder().encode(JSONValue.object(record)))
    }
}
