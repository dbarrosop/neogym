import Foundation
import Nhost

/// Health imports are network-only. Verify the initiating owner after refreshing,
/// then pin the bearer so a session switch cannot redirect the write.
struct HealthImportWriter: Sendable {
    let client: NhostClient
    let ownerUserId: String

    func execute<Response: Decodable & Sendable>(
        _ type: Response.Type, query: String, variables: [String: JSONValue], operationName: String
    ) async throws -> Response {
        do {
            try Task.checkCancellation()
            guard !ownerUserId.isEmpty,
                  let session = try await client.refreshSession(marginSeconds: 60),
                  session.user?.id == ownerUserId else {
                throw CancellationError()
            }
            try Task.checkCancellation()
            let response = try await client.graphql.request(
                type,
                query: query,
                variables: variables,
                operationName: operationName,
                headers: ["Authorization": "Bearer \(session.accessToken)"]
            )
            return try GraphQLResponseMapper.unwrap(response.body, operationName: operationName)
        } catch let error as CancellationError {
            throw error
        } catch {
            throw GraphQLDomainError.map(error)
        }
    }
}
