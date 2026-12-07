import CoreGraphics
import Foundation
import Nhost

/// Authenticated, uncached Storage access for private exercise images. No
/// credentials or decoded images are persisted by this service.
public struct ExerciseImageAccess: Sendable {
    public let owner: String
    private let graphQL: any GraphQLServicing
    private let files: URL
    private let bearer: ProgressPhotoBearer
    private let transport: ProgressPhotoTransport

    public init?(client: NhostClient, graphQL: any GraphQLServicing, owner: String) {
        let urls = client.serviceURLs
        guard !owner.isEmpty, Self.secureEndpoint(urls.auth), Self.secureEndpoint(urls.storage) else { return nil }
        let transport = ProgressPhotoTransport()
        let refresh = SessionRefresher(auth: AuthClient(baseURL: urls.auth, transport: transport.sdkTransport),
                                       store: client.sessionStore)
        self.owner = owner
        self.graphQL = graphQL
        self.files = urls.storage.appendingPathComponent("files")
        self.transport = transport
        self.bearer = ProgressPhotoBearer(owner: owner, current: { try await client.getUserSession() }, refresh: {
            defer { withExtendedLifetime(transport) {} }
            return try await refresh.refreshSession()
        })
    }

    private static func secureEndpoint(_ url: URL) -> Bool {
        url.scheme == "https" && url.host != nil && url.user == nil && url.password == nil && url.query == nil && url.fragment == nil
    }

    public func writeImage(_ jpeg: Data?, exerciseId: String, slot: Int) async throws -> String? {
        guard slot == 1 || slot == 2, ProgressPhoto.canonical(exerciseId) else { throw ExerciseEditorError.imageFailed }
        let fileId: String?
        if let jpeg {
            guard !jpeg.isEmpty, jpeg.count <= ProgressPhotoImage.jpegLimit else { throw ExerciseEditorError.imageFailed }
            fileId = try await reserveAndUpload(jpeg, exerciseId: exerciseId, slot: slot)
        } else {
            fileId = nil
        }
        try Task.checkCancellation()
        try await bearer.checkOwner()
        struct Linked: Decodable, Sendable { let updateExercise: ID? }
        let field = slot == 1 ? "image1FileId" : "image2FileId"
        let data: Linked = try await graphQL.execute(
            query: """
            mutation SetExerciseImage($id: uuid!, $set: exercises_set_input!) {
              updateExercise(pk_columns: { id: $id }, _set: $set) { id }
            }
            """,
            variables: ["id": .string(exerciseId), "set": .object([field: fileId.map(JSONValue.string) ?? .null])],
            operationName: "SetExerciseImage"
        )
        guard data.updateExercise?.id == exerciseId else { throw ExerciseEditorError.imageFailed }
        try await bearer.checkOwner()
        return fileId
    }

    private func reserveAndUpload(_ jpeg: Data, exerciseId: String, slot: Int) async throws -> String {
        try await bearer.checkOwner()
        struct Reserved: Decodable, Sendable { let insertExerciseImageUpload: ID? }
        let data: Reserved = try await graphQL.execute(
            query: """
            mutation ReserveExerciseImage($object: exerciseImageUploads_insert_input!) {
              insertExerciseImageUpload(object: $object) { id }
            }
            """,
            variables: ["object": .object(["exerciseId": .string(exerciseId), "slot": .number(Double(slot))])],
            operationName: "ReserveExerciseImage"
        )
        guard let id = data.insertExerciseImageUpload?.id, ProgressPhoto.canonical(id) else { throw ExerciseEditorError.imageFailed }
        var request = try await authorized(files)
        let boundary = "NeoGym-\(UUID().uuidString)"
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = ProgressPhotoRepository.multipart(jpeg, id: id, boundary: boundary,
                                                              bucket: "custom_exercise_images", filename: "exercise-image.jpg")
        let (status, response, _) = try await transport.request(request, limit: 64 * 1024, uploading: true)
        try await bearer.checkOwner()
        struct Uploaded: Decodable { let processedFiles: [ProgressPhoto.File] }
        guard (200..<300).contains(status),
              try JSONDecoder().decode(Uploaded.self, from: response).processedFiles == [.init(id: id, isUploaded: true)] else {
            throw ExerciseEditorError.imageFailed
        }
        return id
    }

    public func image(id: String, thumbnail: Bool) async throws -> CGImage {
        let bytes = try await imageBytes(id: id)
        try Task.checkCancellation()
        let image = try await Self.decode(bytes, thumbnail: thumbnail)
        try await bearer.checkOwner()
        return image
    }

    @concurrent
    private static func decode(_ bytes: Data, thumbnail: Bool) async throws -> CGImage {
        try ProgressPhotoImage.display(bytes, thumbnail: thumbnail)
    }

    private func imageBytes(id: String) async throws -> Data {
        guard ProgressPhoto.canonical(id) else { throw ExerciseEditorError.imageFailed }
        let request = try await authorized(files.appendingPathComponent(id))
        let (status, bytes, _) = try await transport.request(request, limit: ProgressPhotoImage.jpegLimit, image: true)
        try await bearer.checkOwner()
        guard status == 200, !bytes.isEmpty else { throw ExerciseEditorError.imageFailed }
        return bytes
    }

    private func authorized(_ url: URL) async throws -> URLRequest {
        let token = try await bearer.token()
        try await bearer.checkOwner()
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 45)
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }

    private struct ID: Decodable, Sendable { let id: String }
}
