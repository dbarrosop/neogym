import NeoGymKit
import SwiftUI

struct ExerciseEditorView: View {
    let exerciseId: String?
    let userId: String
    let repository: any ExercisesRepositoryProtocol
    let onSaved: (String) -> Void
    let onDeleted: (String) -> Void
    let onExerciseChanged: () -> Void
    let onCancel: () -> Void

    @Environment(\.exerciseImageAccess) private var imageAccess
    @State private var draft = ExerciseDraft()
    @State private var original: ExerciseEditorRecord?
    @State private var loadError: String?
    @State private var loadAttempt = 0
    @State private var saveError: String?
    @State private var saving = false
    @State private var deleting = false
    @State private var confirmingDelete = false
    @State private var updatingArchive = false
    @State private var archived = false
    @State private var pendingImages: Set<Int> = []

    private var editing: Bool { exerciseId != nil }
    private var ready: Bool { !editing || original != nil }
    private var mutatingExercise: Bool { saving || deleting || updatingArchive }
    private var busy: Bool { mutatingExercise || !pendingImages.isEmpty }

    var body: some View {
        Group {
            if ready {
                FormScrollContainer {
                    details
                    muscles
                    logging
                    FormSection(header: "How to") {
                        FormTextAreaRow(placeholder: "One step per line (optional)", text: $draft.instructions, accessibilityLabel: "Instructions")
                    }
                    if let saveError {
                        FeedbackBanner(message: saveError)
                    }
                    if let original {
                        if let imageAccess, imageAccess.owner == userId {
                            ExerciseImageFields(record: original, access: imageAccess, pendingSlots: $pendingImages, onChanged: onExerciseChanged)
                                .disabled(confirmingDelete)
                        }
                        availability(original)
                        VStack(alignment: .leading, spacing: NeoGymTheme.spacingSM) {
                            Text(original.deleteDescription)
                                .font(.footnote)
                                .foregroundStyle(NeoGymTheme.textSecondary)
                            FormDeleteButton(
                                title: deleting ? "Deleting…" : "Delete exercise",
                                isDisabled: busy || !original.canDelete
                            ) { confirmingDelete = true }
                        }
                    }
                }
                .disabled(mutatingExercise)
            } else if let loadError {
                AppErrorStateView(title: "Couldn’t open exercise", message: loadError) { loadAttempt += 1 }
            } else {
                AppLoadingStateView(title: "Loading exercise")
            }
        }
        .navigationTitle(editing ? "Edit exercise" : "New exercise")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .nativeFormActionToolbar(
            submitLabel: editing ? "Save" : "Create exercise",
            isSubmitting: mutatingExercise,
            isSubmitEnabled: ready && draft.canSave && !busy,
            isCancelEnabled: !busy,
            onCancel: onCancel,
            onSubmit: submit
        )
        .confirmationDialog(
            "Delete \(original?.name ?? "exercise")?",
            isPresented: $confirmingDelete,
            titleVisibility: .visible,
            presenting: original
        ) { record in
            Button("Delete exercise", role: .destructive) { delete(record) }
            Button("Cancel", role: .cancel) {}
        } message: { record in
            Text("\(record.deleteDescription) This can’t be undone.")
        }
        .task(id: loadAttempt) { await load() }
    }

    private var details: some View {
        FormSection(
            header: "Details",
            footer: editing ? "An existing exercise can’t switch between strength and cardio." : "Only you can see and use this exercise."
        ) {
            FormLabeledTextRow(label: "Name", placeholder: "e.g. Belt squat", text: $draft.name, capitalization: .words)
            RowSeparator()
            if editing && draft.isCardio {
                FormRow {
                    LabeledContent("Category", value: "Cardio")
                }
            } else {
                choice(
                    "Category", $draft.category,
                    options: editing ? ExerciseEditorChoices.categories.filter { $0 != "cardio" } : ExerciseEditorChoices.categories,
                    empty: nil
                )
            }
            RowSeparator()
            choice("Equipment", $draft.equipment, options: ExerciseEditorChoices.equipment, empty: "Not specified")
            RowSeparator()
            choice("Level", $draft.level, options: ExerciseEditorChoices.levels, empty: "Not specified")
        }
    }

    private var muscles: some View {
        FormSection(header: "Muscles", footer: editing ? "Changing muscle targets also changes how past sets count in Progress." : nil) {
            choice("Primary muscle", $draft.primaryMuscleGroup, options: ExerciseEditorChoices.muscles, empty: "Choose a muscle")
                .onChange(of: draft.primaryMuscleGroup) { _, value in draft.secondaryMuscles.remove(value) }
            RowSeparator()
            DisclosureGroup {
                ForEach(ExerciseEditorChoices.muscles.filter { $0 != draft.primaryMuscleGroup }, id: \.self) { muscle in
                    Toggle(ExerciseEditorChoices.label(muscle), isOn: Binding(
                        get: { draft.secondaryMuscles.contains(muscle) },
                        set: { selected in
                            if selected { draft.secondaryMuscles.insert(muscle) }
                            else { draft.secondaryMuscles.remove(muscle) }
                        }
                    ))
                    .frame(minHeight: 44)
                }
            } label: {
                LabeledContent("Secondary muscles", value: String(draft.secondaryMuscles.subtracting([draft.primaryMuscleGroup]).count))
                    .frame(minHeight: 44)
            }
            .padding(.horizontal, NeoGymTheme.spacingMD)
        }
    }

    @ViewBuilder
    private var logging: some View {
        if draft.isCardio {
            if editing {
                FormSection(header: "Cardio logging") {
                    FormRow {
                        Text("The metrics used to log this exercise stay the same.")
                            .foregroundStyle(NeoGymTheme.textSecondary)
                    }
                }
            } else {
                FormSection(header: "Cardio logging", footer: draft.cardioPreset.metrics) {
                    FormRow {
                        LabeledContent("Metrics preset") {
                            Picker("Metrics preset", selection: $draft.cardioPreset) {
                                ForEach(CardioExercisePreset.allCases, id: \.self) { preset in
                                    Text(preset.title).tag(preset)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                        }
                    }
                }
            }
        } else {
            FormSection(header: "Strength logging", footer: "When logged weight is per side, volume counts both sides.") {
                choice("Force", $draft.force, options: ExerciseEditorChoices.forces, empty: "Not specified")
                RowSeparator()
                choice("Mechanic", $draft.mechanic, options: ExerciseEditorChoices.mechanics, empty: "Not specified")
                RowSeparator()
                FormRow {
                    Toggle("Logged weight is per side", isOn: $draft.doubleWeight)
                }
            }
        }
    }

    private func choice(_ label: String, _ value: Binding<String>, options: [String], empty: String?) -> some View {
        FormRow {
            LabeledContent(label) {
                Picker(label, selection: value) {
                    if let empty { Text(empty).tag("") }
                    if !value.wrappedValue.isEmpty, !options.contains(value.wrappedValue) {
                        Text(ExerciseEditorChoices.label(value.wrappedValue)).tag(value.wrappedValue)
                    }
                    ForEach(options, id: \.self) { option in
                        Text(ExerciseEditorChoices.label(option)).tag(option)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .accessibilityIdentifier("exercise-choice-\(label)")
            }
        }
    }

    private func load() async {
        guard let exerciseId, original == nil else { return }
        loadError = nil
        do {
            guard let record = try await repository.editableExercise(id: exerciseId) else {
                throw ExerciseEditorError.missingExercise
            }
            guard record.isOwned(by: userId) else { throw ExerciseEditorError.readOnly }
            try Task.checkCancellation()
            draft = record.draft
            archived = record.isArchived
            original = record
        } catch where GraphQLDomainError.isCancellation(error) {
            return
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func availability(_ record: ExerciseEditorRecord) -> some View {
        FormSection(header: "Availability", footer: archived
            ? "Restore this exercise to make it available for new selections."
            : "Archive to hide it from new selections without changing existing workouts or sessions.") {
            FormRow {
                Button(archived ? "Restore exercise" : "Archive exercise") {
                    setArchived(!archived, record: record)
                }
                .disabled(busy)
            }
        }
    }

    private func setArchived(_ value: Bool, record: ExerciseEditorRecord) {
        guard record.isOwned(by: userId), !busy else { return }
        saveError = nil
        updatingArchive = true
        Task {
            defer { updatingArchive = false }
            do {
                try await repository.setExerciseArchived(id: record.id, archived: value)
                archived = value
                onExerciseChanged()
            } catch where GraphQLDomainError.isCancellation(error) {
                return
            } catch {
                saveError = error.localizedDescription
            }
        }
    }

    private func delete(_ record: ExerciseEditorRecord) {
        guard record.isOwned(by: userId), record.canDelete, !busy else { return }
        saveError = nil
        deleting = true
        Task {
            defer { deleting = false }
            do {
                try await repository.deleteExercise(record)
                onDeleted(record.id)
            } catch where GraphQLDomainError.isCancellation(error) {
                return
            } catch {
                saveError = error.localizedDescription
            }
        }
    }

    private func submit() {
        guard ready, draft.canSave, !busy else { return }
        saveError = nil
        saving = true
        let input = draft
        Task {
            defer { saving = false }
            do {
                let id: String
                if let original {
                    try await repository.updateExercise(input, original: original)
                    id = original.id
                } else {
                    id = try await repository.createExercise(input)
                }
                onSaved(id)
            } catch where GraphQLDomainError.isCancellation(error) {
                return
            } catch {
                saveError = error.localizedDescription
            }
        }
    }
}
