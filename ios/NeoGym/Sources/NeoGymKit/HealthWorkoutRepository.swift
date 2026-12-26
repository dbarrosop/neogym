import Foundation
import Nhost

/// Network-only. Each write refreshes the managed session, verifies the cursor
/// owner and pins that fresh token so an account switch cannot redirect a batch.
public struct HealthWorkoutRepository: HealthWorkoutStoring {
    private let writer: HealthImportWriter

    public init(client: NhostClient, ownerUserId: String) {
        writer = HealthImportWriter(client: client, ownerUserId: ownerUserId)
    }

    public func upsert(_ snapshots: [HealthWorkoutSnapshot]) async throws {
        guard !snapshots.isEmpty else { return }
        let objects: JSONValue = .array(snapshots.map { snapshot in
            .object([
                "healthkitUuid": GraphQLScalars.uuid(snapshot.healthkitUuid),
                "raw": GraphQLScalars.jsonb(snapshot.raw)
            ])
        })
        let response: UpsertHealthWorkoutsData = try await writer.execute(
            UpsertHealthWorkoutsData.self,
            query: Self.upsertMutation,
            variables: ["objects": objects],
            operationName: "UpsertHealthWorkouts"
        )
        guard response.insertHealthWorkouts?.affectedRows == snapshots.count else {
            throw GraphQLDomainError.missingData(operationName: "UpsertHealthWorkouts")
        }
    }

    public func delete(healthkitIds: [String]) async throws {
        guard !healthkitIds.isEmpty else { return }
        let response: DeleteHealthWorkoutsData = try await writer.execute(
            DeleteHealthWorkoutsData.self,
            query: Self.deleteMutation,
            variables: ["ids": .array(healthkitIds.map(GraphQLScalars.uuid))],
            operationName: "DeleteHealthWorkouts"
        )
        guard response.deleteHealthWorkouts != nil else {
            throw GraphQLDomainError.missingData(operationName: "DeleteHealthWorkouts")
        }
    }

    public static let upsertMutation = """
    mutation UpsertHealthWorkouts($objects: [healthWorkout_insert_input!]!) {
      insertHealthWorkouts(
        objects: $objects,
        on_conflict: { constraint: health_workouts_user_healthkit_uuid_key, update_columns: [raw] }
      ) { affectedRows: affected_rows }
    }
    """

    public static let deleteMutation = """
    mutation DeleteHealthWorkouts($ids: [uuid!]!) {
      deleteHealthWorkouts(where: { healthkitUuid: { _in: $ids } }) { affectedRows: affected_rows }
    }
    """
}

private struct UpsertHealthWorkoutsData: Decodable, Sendable {
    let insertHealthWorkouts: HealthWorkoutMutationPayload?
}

private struct DeleteHealthWorkoutsData: Decodable, Sendable {
    let deleteHealthWorkouts: HealthWorkoutMutationPayload?
}

private struct HealthWorkoutMutationPayload: Decodable, Sendable {
    let affectedRows: Int
}
