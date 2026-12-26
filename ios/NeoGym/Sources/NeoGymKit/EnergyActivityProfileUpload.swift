import Foundation
import Nhost

public extension EnergyActivityProfile {
    /// Replace the single owner-scoped summary, never a daily_energy row.
    func upload(client: NhostClient, ownerID: String) async throws {
        let writer = HealthImportWriter(client: client, ownerUserId: ownerID)
        let response = try await writer.execute(
            ActivityProfileUploadResponse.self,
            query: Self.upsertMutation,
            variables: ["object": .object([
                "profileOn": GraphQLScalars.date(profileOn),
                "dayCount": .integer(Int64(dayCount)),
                "remainingKcal": GraphQLScalars.jsonb(.array(remainingKcal.map(JSONValue.number)))
            ])],
            operationName: "UpsertEnergyActivityProfile"
        )
        guard response.insertEnergyActivityProfile?.profileOn == profileOn else {
            throw GraphQLDomainError.missingData(operationName: "UpsertEnergyActivityProfile")
        }
    }

    private static let upsertMutation = """
    mutation UpsertEnergyActivityProfile($object: energyActivityProfile_insert_input!) {
      insertEnergyActivityProfile(object: $object, on_conflict: {
        constraint: energy_activity_profiles_pkey,
        update_columns: [profileOn, dayCount, remainingKcal]
      }) { profileOn }
    }
    """
}

private struct ActivityProfileUploadResponse: Decodable, Sendable {
    struct Saved: Decodable, Sendable { let profileOn: String }
    let insertEnergyActivityProfile: Saved?
}
