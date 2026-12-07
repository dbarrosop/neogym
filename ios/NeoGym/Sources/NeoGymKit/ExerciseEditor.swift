import Foundation

/// Fixed catalog choices from the user-role SDL. Blank optional fields are sent as null.
public enum ExerciseEditorChoices {
    public static let categories = ["strength", "cardio", "olympic_weightlifting", "plyometrics", "powerlifting", "stretching", "strongman"]
    public static let muscles = [
        "abdominals", "abductors", "adductors", "biceps", "calves", "chest", "forearms", "front_delts",
        "glutes", "hamstrings", "lats", "lower_back", "middle_back", "neck", "quadriceps", "rear_delts",
        "shoulders", "side_delts", "traps", "triceps"
    ]
    public static let equipment = [
        "bands", "barbell", "body_only", "cable", "dumbbell", "exercise_ball", "ez_curl_bar", "foam_roll",
        "kettlebells", "machine", "medicine_ball", "other"
    ]
    public static let levels = ["beginner", "intermediate", "expert"]
    public static let forces = ["pull", "push", "static"]
    public static let mechanics = ["compound", "isolation"]

    public static func label(_ value: String) -> String {
        value == "shoulders" ? "Shoulders (unspecified)" : value.replacingOccurrences(of: "_", with: " ").capitalized
    }
}

public enum CardioExercisePreset: String, CaseIterable, Sendable {
    case distance, stairs, intervals

    public var title: String { rawValue.capitalized }

    public var metrics: String {
        switch self {
        case .distance: "Duration, distance, calories, heart rate"
        case .stairs: "Duration, floors, steps, calories"
        case .intervals: "Duration, rounds, calories"
        }
    }

    func schema() throws -> JSONValue {
        guard let url = Bundle.module.url(forResource: "cardio-exercise-presets", withExtension: "json"),
              let schema = try JSONDecoder().decode([String: JSONValue].self, from: Data(contentsOf: url))[rawValue] else {
            throw ExerciseEditorError.missingPreset
        }
        return schema
    }
}

public enum ExerciseEditorError: LocalizedError, Sendable {
    case missingExercise, readOnly, incomplete, kindChanged, missingPreset, saveFailed, duplicateName
    case deleteFailed, usedInSession, usedInOtherWorkout, imageFailed, invalidCategory

    public var errorDescription: String? {
        switch self {
        case .missingExercise: "This exercise was deleted or isn't shared with you."
        case .readOnly: "You can only edit your own private exercises."
        case .incomplete: "Enter a name and choose a primary muscle."
        case .kindChanged: "An existing exercise can't switch between strength and cardio."
        case .missingPreset: "The cardio metrics preset couldn't be loaded."
        case .saveFailed: "The exercise could not be saved. It may no longer be available to edit."
        case .duplicateName: "You already have an exercise with this name. Check archived exercises too."
        case .invalidCategory: "Choose a category."
        case .deleteFailed: "Couldn’t delete this exercise. Reopen the editor to check whether it’s still available or in use."
        case .usedInSession: "This exercise is used in session history and can’t be deleted."
        case .usedInOtherWorkout: "This exercise is used in a workout you can’t edit."
        case .imageFailed: "Couldn’t update the exercise image. Try again."
        }
    }
}

public struct ExerciseDraft: Sendable, Equatable {
    public var name = ""
    public var primaryMuscleGroup = ""
    public var category = "strength"
    public var equipment = ""
    public var level = ""
    public var instructions = ""
    public var secondaryMuscles: Set<String> = []
    public var force = ""
    public var mechanic = ""
    public var doubleWeight = false
    public var cardioPreset: CardioExercisePreset = .distance

    public init() {}

    init(_ exercise: ExerciseEditorRecord) {
        name = exercise.name
        primaryMuscleGroup = exercise.primaryMuscleGroup
        category = exercise.category ?? "strength"
        equipment = exercise.equipment ?? ""
        level = exercise.level ?? ""
        instructions = exercise.instructions.joined(separator: "\n")
        secondaryMuscles = Set(exercise.secondaryMuscleGroups.map(\.muscleGroup))
        force = exercise.strength?.force ?? ""
        mechanic = exercise.strength?.mechanic ?? ""
        doubleWeight = exercise.strength?.doubleWeight ?? false
    }

    public var isCardio: Bool { category == "cardio" }
    public var canSave: Bool { hasNameAndMuscle && ExerciseEditorChoices.categories.contains(category) }

    private var hasNameAndMuscle: Bool {
        !cleanName.isEmpty && ExerciseEditorChoices.muscles.contains(primaryMuscleGroup)
    }

    var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var selectedSecondaries: [String] { secondaryMuscles.subtracting([primaryMuscleGroup]).sorted() }

    func baseFields(preserving originalInstructions: [String]? = nil) throws -> [String: JSONValue] {
        guard hasNameAndMuscle else { throw ExerciseEditorError.incomplete }
        guard ExerciseEditorChoices.categories.contains(category) else { throw ExerciseEditorError.invalidCategory }
        let steps: [String]
        if let originalInstructions, originalInstructions.joined(separator: "\n") == instructions {
            steps = originalInstructions
        } else {
            steps = instructions.split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
        return [
            "name": .string(cleanName), "primaryMuscleGroup": .string(primaryMuscleGroup),
            "category": .string(category), "equipment": Self.optionalString(equipment),
            "level": Self.optionalString(level), "instructions": .array(steps.map(JSONValue.string))
        ]
    }

    var strengthFields: JSONValue {
        .object(["doubleWeight": .bool(doubleWeight), "force": Self.optionalString(force),
                 "mechanic": Self.optionalString(mechanic)])
    }

    var cardioFields: JSONValue {
        get throws { .object(["metricsSchema": try cardioPreset.schema()]) }
    }

    var secondaryRows: [JSONValue] { selectedSecondaries.map { .object(["muscleGroup": .string($0)]) } }

    func insertInput() throws -> JSONValue {
        var fields = try baseFields()
        if isCardio {
            fields["cardio"] = .object(["data": try cardioFields])
        } else {
            fields["strength"] = .object(["data": strengthFields])
        }
        if !selectedSecondaries.isEmpty {
            fields["secondaryMuscleGroups"] = .object(["data": .array(secondaryRows)])
        }
        return .object(fields)
    }

    func updateVariables(original: ExerciseEditorRecord) throws -> [String: JSONValue] {
        guard !original.isPublic else { throw ExerciseEditorError.readOnly }
        guard isCardio == (original.category == "cardio") else { throw ExerciseEditorError.kindChanged }
        let before = Set(original.secondaryMuscleGroups.map(\.muscleGroup))
        let after = Set(selectedSecondaries)
        let removed = before.subtracting(after).sorted().map(JSONValue.string)
        let added = after.subtracting(before).sorted().map { muscle -> JSONValue in
            .object(["exerciseId": GraphQLScalars.uuid(original.id), "muscleGroup": .string(muscle)])
        }
        return [
            "id": GraphQLScalars.uuid(original.id), "set": .object(try baseFields(preserving: original.instructions)),
            "strength": strengthFields, "isStrength": .bool(!isCardio),
            "removed": .array(removed), "hasRemoved": .bool(!removed.isEmpty),
            "added": .array(added), "hasAdded": .bool(!added.isEmpty)
        ]
    }

    private static func optionalString(_ value: String) -> JSONValue { value.isEmpty ? .null : .string(value) }
}

/// Network-only form baseline; does not load exercise history, images or the cardio schema.
public struct ExerciseEditorRecord: Decodable, Sendable {
    public let id: String
    let userId: String?
    let isPublic: Bool
    let archived: Bool?
    public var isArchived: Bool { archived == true }
    public let name: String
    public let image1FileId: String?
    public let image2FileId: String?
    let primaryMuscleGroup: String
    let category: String?
    let equipment: String?
    let level: String?
    let instructions: [String]
    let strength: ExerciseStrengthDetail?
    let secondaryMuscleGroups: [ExerciseSecondaryMuscle]
    let workoutExercises: [WorkoutLink]
    let workoutSessionExercises: [SessionLink]

    struct WorkoutLink: Decodable, Sendable {
        struct Workout: Decodable, Sendable {
            let id: String
            let userId: String?
            let isPublic: Bool
        }
        let id: String
        let workout: Workout
    }

    struct SessionLink: Decodable, Sendable { let id: String }

    public var deleteDescription: String {
        if let deleteBlockedReason { return deleteBlockedReason.localizedDescription }
        let count = Set(workoutExercises.map(\.workout.id)).count
        return count == 0 ? "This permanently removes the exercise from your library."
            : "This also removes the exercise from \(count) of your workouts."
    }

    public var canDelete: Bool { deleteBlockedReason == nil }

    var deleteBlockedReason: ExerciseEditorError? {
        guard !isPublic, let userId else { return .readOnly }
        if !workoutSessionExercises.isEmpty { return .usedInSession }
        if workoutExercises.contains(where: { $0.workout.isPublic || $0.workout.userId != userId }) {
            return .usedInOtherWorkout
        }
        return nil
    }

    public var draft: ExerciseDraft { ExerciseDraft(self) }

    public func isOwned(by userId: String) -> Bool {
        !isPublic && self.userId == userId
    }
}
