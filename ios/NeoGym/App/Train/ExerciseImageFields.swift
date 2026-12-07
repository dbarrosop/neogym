import CoreTransferable
import NeoGymKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// This editor is mounted only for an owner-signed-in live exercise. Demo and
/// create forms have no PhotosPicker and cannot submit remote image writes.
struct ExerciseImageFields: View {
    let record: ExerciseEditorRecord
    let access: ExerciseImageAccess
    @Binding var pendingSlots: Set<Int>
    let onChanged: () -> Void

    var body: some View {
        FormSection(header: "Exercise images", footer: "Only you can see your uploads. Image changes save immediately.") {
            ExerciseImageSlot(recordId: record.id, slot: 1, image: record.image1FileId, access: access, pendingSlots: $pendingSlots, onChanged: onChanged)
            RowSeparator()
            ExerciseImageSlot(recordId: record.id, slot: 2, image: record.image2FileId, access: access, pendingSlots: $pendingSlots, onChanged: onChanged)
        }
    }
}

private struct ExerciseImageSlot: View {
    let recordId: String
    let slot: Int
    let access: ExerciseImageAccess
    @Binding var pendingSlots: Set<Int>
    let onChanged: () -> Void
    @State private var fileId: String?
    @State private var selected: PhotosPickerItem?
    @State private var removing = false
    @State private var error: String?

    init(recordId: String, slot: Int, image: String?, access: ExerciseImageAccess, pendingSlots: Binding<Set<Int>>, onChanged: @escaping () -> Void) {
        self.recordId = recordId
        self.slot = slot
        self.access = access
        _pendingSlots = pendingSlots
        self.onChanged = onChanged
        _fileId = State(initialValue: image)
    }

    var body: some View {
        FormRow {
            VStack(alignment: .leading, spacing: NeoGymTheme.spacingSM) {
                Text("Image \(slot)")
                if let fileId {
                    PrivateExerciseImage(fileId: fileId) { StorageImagePlaceholderView() }
                        .frame(maxWidth: .infinity)
                        .frame(height: 140)
                        .clipShape(RoundedRectangle(cornerRadius: NeoGymTheme.radiusMD))
                        .accessibilityLabel("Exercise image \(slot)")
                }
                PhotosPicker(selection: Binding(get: { selected }, set: { item in
                    selected = item
                    if item != nil { pendingSlots.insert(slot) }
                }), matching: .images, preferredItemEncoding: .current) {
                    Text(fileId == nil ? "Choose image \(slot)" : "Replace image \(slot)")
                }
                if fileId != nil {
                    Button("Remove image \(slot)") {
                        pendingSlots.insert(slot)
                        removing = true
                    }
                    .foregroundStyle(NeoGymTheme.destructive)
                }
                if selected != nil || removing {
                    ProgressView("Updating image…")
                }
                if let error {
                    FeedbackBanner(message: error)
                }
            }
            .padding(.vertical, NeoGymTheme.spacingSM)
        }
        .disabled(selected != nil || removing)
        .task(id: selected) {
            guard let selected else { return }
            error = nil
            defer {
                self.selected = nil
                pendingSlots.remove(slot)
            }
            do {
                guard let image = try await selected.loadTransferable(type: PickedExerciseImage.self) else {
                    throw ExerciseEditorError.imageFailed
                }
                try await changeImage(image.jpeg)
            } catch where GraphQLDomainError.isCancellation(error) {
                return
            } catch {
                self.error = "Couldn’t add this image. Choose a JPEG, PNG or HEIC still and try again."
            }
        }
        .task(id: removing) {
            guard removing else { return }
            error = nil
            defer {
                removing = false
                pendingSlots.remove(slot)
            }
            do {
                try await changeImage(nil)
            } catch where GraphQLDomainError.isCancellation(error) {
                return
            } catch {
                self.error = "Couldn’t remove this image. Try again."
            }
        }
    }

    private func changeImage(_ jpeg: Data?) async throws {
        let updated = try await access.writeImage(jpeg, exerciseId: recordId, slot: slot)
        try Task.checkCancellation()
        fileId = updated
        onChanged()
    }
}

private struct PickedExerciseImage: Transferable {
    let jpeg: Data

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            Self(jpeg: try ProgressPhotoImage.prepare(file: received.file))
        }
    }
}
