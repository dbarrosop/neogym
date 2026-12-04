import NeoGymKit
import SwiftUI

private let exerciseCardVerticalInset: CGFloat = 14

struct SessionExerciseCardActions {
    let toggle: () -> Void
    let openDetails: () -> Void
    let remove: () -> Void
}

/// Strength exercise: one summary line (with "last time") when collapsed;
/// when open, the image and Recent panel, logged sets and the inline next-set
/// row. The Recent panel stands in for per-set "last" captions.
struct StrengthExerciseCard: View {
    let row: SessionExerciseRow
    let index: Int
    let isExpanded: Bool
    let lastTime: SessionPriorStrengthEntry?
    /// Up to three earlier sessions with sets, newest first, for the open card.
    let recent: [SessionPriorStrengthEntry]
    @Binding var draft: NextSetDraft
    let isLogging: Bool
    let isMutating: Bool
    let actions: SessionExerciseCardActions
    let onLog: () -> Void
    let onEditSet: (SessionStrengthSet) -> Void
    let onRequestDeleteSet: (SessionStrengthSet) -> Void
    let onEditDraft: (NextSetDraft) -> Void

    private var sets: [SessionStrengthSet] {
        row.workoutSessionStrengthSets.sorted { $0.setNumber < $1.setNumber }
    }

    private var status: SessionExerciseStatus {
        SessionLogging.strengthStatus(sets: sets, lastTime: lastTime)
    }

    var body: some View {
        let inset = NeoGymTheme.spacingSM
        let summary = isExpanded ? nil : SessionLogging.collapsedSummary(sets: sets, lastTime: lastTime)
        let trailing = summary != nil && !sets.isEmpty ? SessionLogging.lastTimeTrailing(lastTime) : nil
        VStack(alignment: .leading, spacing: 10) {
            ExerciseCardHeader(
                row: row,
                index: index,
                status: status,
                isExpanded: isExpanded,
                meta: row.exercise.doubleWeight ? "per side" : nil,
                collapsedSummaryDescription: [summary, trailing].compactMap { $0 }.joined(separator: ", "),
                horizontalInset: inset,
                actions: actions
            ) {
                if let summary { collapsedLine(summary, trailing: trailing) }
            }
            if isExpanded {
                SessionExerciseMedia(exercise: row.exercise, recent: recent)
                ForEach(Array(sets.enumerated()), id: \.element.id) { offset, set in
                    loggedSetRow(set, lastTimeSet: SessionLogging.lastTimeSet(at: offset, lastTime: lastTime))
                }
                nextSetRow
            }
        }
        .padding(.horizontal, isExpanded ? inset : 0)
        .padding(.vertical, isExpanded ? exerciseCardVerticalInset : 0)
        .cardSurface()
        .overlay {
            if isExpanded {
                RoundedRectangle(cornerRadius: NeoGymTheme.radiusXL, style: .continuous)
                    .strokeBorder(NeoGymTheme.accent, lineWidth: 2)
            }
        }
    }

    private func collapsedLine(_ summary: String, trailing: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: NeoGymTheme.spacingXS) {
            Text(summary)
                .font(sets.isEmpty ? .subheadline : .subheadline.weight(.semibold))
                .foregroundStyle(sets.isEmpty ? NeoGymTheme.textSecondary : NeoGymTheme.text)
                .lineLimit(2)
            Spacer(minLength: NeoGymTheme.spacingXS)
            if let trailing {
                Text(trailing)
                    .font(.footnote)
                    .foregroundStyle(NeoGymTheme.textSecondary)
                    .lineLimit(1)
            }
        }
        .monospacedDigit()
    }

    private func loggedSetRow(_ set: SessionStrengthSet, lastTimeSet: SessionStrengthSet?) -> some View {
        Button {
            onEditSet(set)
        } label: {
            HStack(spacing: 10) {
                Text("\(set.setNumber)")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(NeoGymTheme.textSecondary)
                    .frame(minWidth: 18)
                Text(StrengthSetFormatting.setSummary(set, doubleWeight: row.exercise.doubleWeight, includeSideSuffix: false))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(NeoGymTheme.text)
                Spacer(minLength: NeoGymTheme.spacingXS)
                Image(systemName: "checkmark")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(NeoGymTheme.positive)
                    .accessibilityHidden(true)
            }
            .monospacedDigit()
            .padding(.horizontal, 10)
            .frame(minHeight: NeoGymTheme.minimumTapTarget)
            .insetCard(cornerRadius: NeoGymTheme.radiusSM)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(setAccessibilityLabel(set, lastTimeSet: lastTimeSet))
        .accessibilityHint("Edit or delete this set")
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if !isMutating {
                // The row stays until the named confirmation succeeds.
                Button("Delete set", systemImage: "trash") { onRequestDeleteSet(set) }
                    .tint(NeoGymTheme.destructiveFill)
            }
        }
    }

    private var nextSetNumber: Int { StrengthSetNumbering.nextSetNumber(currentSets: sets) }

    private var nextSetRow: some View {
        VStack(alignment: .leading, spacing: NeoGymTheme.spacingXS) {
            ViewThatFits(in: .horizontal) {
                nextSetControls.padding(.horizontal, NeoGymTheme.spacingXS)
                // Use some of the card inset on narrow phones before wrapping.
                nextSetControls
                VStack(alignment: .leading, spacing: NeoGymTheme.spacingXS) {
                    weightStepper
                    HStack(spacing: NeoGymTheme.spacingXS) {
                        repsStepper
                        Spacer(minLength: 0)
                        logButton
                    }
                }
                .padding(.horizontal, NeoGymTheme.spacingXS)
            }
            .padding(.horizontal, -NeoGymTheme.spacingXS)
            if row.exercise.doubleWeight, draft.weight > 0 {
                Text("Weight per side · \(MetricFormat.whole(draft.volume(doubleWeight: true))) kg volume")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(NeoGymTheme.textTertiary)
            }
        }
    }

    private var nextSetControls: some View {
        HStack(spacing: 0) {
            HStack(spacing: NeoGymTheme.spacingXXS) {
                weightStepper
                repsStepper
            }
            Spacer(minLength: NeoGymTheme.spacingXXS)
            logButton
        }
    }

    private var weightStepper: some View {
        ValueStepper(
            value: draft.weightLabel,
            canDecrement: draft.weight > 0,
            decrementLabel: "Less weight",
            incrementLabel: "More weight",
            accessibilityName: "Weight for set \(nextSetNumber)",
            onDecrement: { draft.stepWeight(-1) },
            onIncrement: { draft.stepWeight(1) },
            onTapValue: { onEditDraft(draft) }
        )
    }

    private var repsStepper: some View {
        ValueStepper(
            value: "\(draft.reps)",
            canDecrement: draft.reps > 0,
            decrementLabel: "Fewer reps",
            incrementLabel: "More reps",
            accessibilityName: "Reps for set \(nextSetNumber)",
            onDecrement: { draft.stepReps(-1) },
            onIncrement: { draft.stepReps(1) },
            onTapValue: { onEditDraft(draft) }
        )
    }

    private var logButton: some View {
        Button(action: onLog) {
            Text("Log")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(NeoGymTheme.onFill)
                .fixedSize()
                .padding(NeoGymTheme.spacingXXS)
                .frame(minWidth: NeoGymTheme.minimumTapTarget, minHeight: NeoGymTheme.minimumTapTarget)
                .opacity(isLogging ? 0 : 1)
                .overlay {
                    if isLogging { ProgressView().controlSize(.small).tint(NeoGymTheme.onFill) }
                }
                .background(NeoGymTheme.accent, in: RoundedRectangle(cornerRadius: NeoGymTheme.radiusSM))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isMutating)
        .opacity(isMutating && !isLogging ? 0.5 : 1)
        .accessibilityLabel("Log set \(nextSetNumber)")
    }

    private func setAccessibilityLabel(_ set: SessionStrengthSet, lastTimeSet: SessionStrengthSet?) -> String {
        let summary = StrengthSetFormatting.setSummary(set, doubleWeight: row.exercise.doubleWeight, includeSideSuffix: true)
        let last = lastTimeSet.map { ", last time \(StrengthSetFormatting.lastTimeCell($0))" } ?? ""
        return "Set \(set.setNumber), \(summary)\(last)"
    }
}

/// Cardio exercise: entries open the schema-driven sheet.
struct CardioExerciseCard: View {
    let row: SessionExerciseRow
    let index: Int
    let isExpanded: Bool
    let priorEntries: [SessionPriorCardioEntry]
    let actions: SessionExerciseCardActions
    let onAddEntry: (CardioMetricsSchema) -> Void
    let onEditEntry: (SessionCardioEntryShell, CardioMetricsSchema) -> Void

    var body: some View {
        let inset = NeoGymTheme.spacingMD
        let schema = row.exercise.cardioSchema
        VStack(alignment: .leading, spacing: 10) {
            ExerciseCardHeader(
                row: row,
                index: index,
                status: SessionLogging.cardioStatus(entryCount: row.workoutSessionCardioEntries.count),
                isExpanded: isExpanded,
                meta: "Cardio",
                collapsedSummaryDescription: schema != nil ? summary : "Metrics schema unavailable; entries cannot be logged.",
                horizontalInset: inset,
                actions: actions
            ) {
                if schema != nil {
                    Text(summary)
                        .font(.subheadline)
                        .foregroundStyle(NeoGymTheme.textSecondary)
                } else {
                    CardioMissingSchemaNotice()
                }
            }
            if isExpanded {
                if let schema {
                    CardioEntriesListView(
                        entries: row.workoutSessionCardioEntries,
                        schema: schema,
                        onSelect: { onEditEntry($0, schema) }
                    )
                    CardioPriorSummary(entries: priorEntries, schema: schema)
                    Button {
                        onAddEntry(schema)
                    } label: {
                        Label("Add entry", systemImage: "plus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(NeoGymSecondaryButtonStyle())
                } else {
                    CardioMissingSchemaNotice()
                }
            }
        }
        .padding(.horizontal, isExpanded ? inset : 0)
        .padding(.vertical, isExpanded ? exerciseCardVerticalInset : 0)
        .cardSurface()
    }

    private var summary: String {
        let count = row.workoutSessionCardioEntries.count
        return count == 0 ? "No entries yet" : "\(count) \(count == 1 ? "entry" : "entries")"
    }
}

/// The collapsed heading and summary are one button. In an open card the
/// heading is the collapse button, with a separate visible Options menu.
private struct ExerciseCardHeader<CollapsedSummary: View>: View {
    let row: SessionExerciseRow
    let index: Int
    let status: SessionExerciseStatus
    let isExpanded: Bool
    let meta: String?
    let collapsedSummaryDescription: String
    let horizontalInset: CGFloat
    let actions: SessionExerciseCardActions
    @ViewBuilder let collapsedSummary: () -> CollapsedSummary

    var body: some View {
        HStack(spacing: 10) {
            Button(action: actions.toggle) {
                VStack(alignment: .leading, spacing: 10) {
                    heading
                    if !isExpanded { collapsedSummary() }
                }
                .multilineTextAlignment(.leading)
                // Include the card's padding in the collapsed button's hit area.
                .padding(.horizontal, isExpanded ? 0 : horizontalInset)
                .padding(.vertical, isExpanded ? 0 : exerciseCardVerticalInset)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLabel)
            .accessibilityHint(isExpanded ? "Collapses the exercise" : "Opens the exercise. Options are also available when expanded.")
            .accessibilityAddTraits(.isButton)
            .contextMenu { options }
            .accessibilityActions { options }
            if isExpanded {
                Menu {
                    options
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(NeoGymTheme.textSecondary)
                        .frame(width: NeoGymTheme.minimumTapTarget, height: NeoGymTheme.minimumTapTarget)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Options for \(row.exercise.name)")
            }
        }
    }

    private var heading: some View {
        HStack(spacing: 12) {
            if !isExpanded {
                ExerciseThumbnail(fileId: row.exercise.image1FileId)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(row.exercise.name)
                    .font(.headline)
                    .foregroundStyle(NeoGymTheme.text)
                Text(ExerciseFormatters.enumValue(row.exercise.primaryMuscleGroup))
                    .font(.footnote)
                    .foregroundStyle(NeoGymTheme.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ExerciseStatusBadge(status: status, number: index + 1, isActive: isExpanded)
        }
    }

    @ViewBuilder
    private var options: some View {
        Button("Exercise details", systemImage: "info.circle", action: actions.openDetails)
        Button("Remove from session", systemImage: "minus.circle", role: .destructive, action: actions.remove)
    }

    private var accessibilityLabel: String {
        let state = switch status {
        case .done: "done"
        case .started: "in progress"
        case .todo: "not started"
        }
        let extra = meta.map { ", \($0)" } ?? ""
        let nameAndStatus = "\(row.exercise.name), \(ExerciseFormatters.enumValue(row.exercise.primaryMuscleGroup))\(extra), \(state)"
        return isExpanded ? nameAndStatus : "\(nameAndStatus), \(collapsedSummaryDescription)"
    }
}

struct ExerciseStatusBadge: View {
    let status: SessionExerciseStatus
    let number: Int
    let isActive: Bool

    var body: some View {
        Group {
            if isActive {
                Text("\(number)")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(NeoGymTheme.accentText)
                    .background(Circle().fill(NeoGymTheme.accentSoft).frame(width: 24, height: 24))
            } else {
                switch status {
                case .done:
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(NeoGymTheme.positive)
                        .background(Circle().fill(NeoGymTheme.positive.opacity(0.18)).frame(width: 24, height: 24))
                case .started:
                    Circle()
                        .trim(from: 0, to: 0.5)
                        .stroke(NeoGymTheme.accentText, lineWidth: 2)
                        .rotationEffect(.degrees(-90))
                        .padding(3)
                case .todo:
                    Circle()
                        .strokeBorder(NeoGymTheme.textSecondary, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                }
            }
        }
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }
}

/// The open exercise's larger image, alternating between its frames, beside
/// its three most recent earlier sessions. Either side is left out when the
/// exercise has no images or no history.
struct SessionExerciseMedia: View {
    let exercise: SessionExerciseDetail
    let recent: [SessionPriorStrengthEntry]

    @Environment(\.storageBaseURL) private var storageBaseURL

    private var imageURLs: [URL] {
        guard let storageBaseURL else { return [] }
        return [exercise.image1FileId, exercise.image2FileId].compactMap {
            URL.nhostStorageFile(baseURL: storageBaseURL, fileId: $0)
        }
    }

    var body: some View {
        if !imageURLs.isEmpty || !recent.isEmpty {
            AdaptiveRow(spacing: 10, alignment: .top) {
                if !imageURLs.isEmpty {
                    AlternatingStorageImageView(urls: imageURLs, aspectRatio: 1, cornerRadius: NeoGymTheme.radiusSM)
                        .frame(width: 128, height: 128)
                        .accessibilityHidden(true)
                }
                if !recent.isEmpty {
                    recentBox
                        .frame(minHeight: imageURLs.isEmpty ? nil : 128)
                }
            }
        }
    }

    private var recentBox: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Recent", systemImage: "clock.arrow.circlepath")
                .font(.caption2.weight(.bold))
                .textCase(.uppercase)
                .foregroundStyle(NeoGymTheme.textSecondary)
            Spacer(minLength: 0)
            ForEach(recent) { entry in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(dateLabel(entry))
                        .font(.caption)
                        .foregroundStyle(NeoGymTheme.textTertiary)
                        .frame(minWidth: 42, alignment: .leading)
                    // Grey and lighter, so it sits behind the sets being logged.
                    Text(SessionLogging.setsSummary(entry.sets) ?? "")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(NeoGymTheme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .accessibilityElement(children: .combine)
            }
            Spacer(minLength: 0)
        }
        .monospacedDigit()
        .padding(.horizontal, NeoGymTheme.spacingSM)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .insetCard(cornerRadius: NeoGymTheme.radiusSM)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Recent sessions")
    }

    private func dateLabel(_ entry: SessionPriorStrengthEntry) -> String {
        guard let date = ExerciseDateParser.parseTimestamp(entry.startedAt) else { return "" }
        return date.formatted(.dateTime.day().month(.abbreviated))
    }
}

/// Tap the value for exact entry; holding either step button only changes the draft.
struct ValueStepper: View {
    let value: String
    let canDecrement: Bool
    let decrementLabel: String
    let incrementLabel: String
    let accessibilityName: String
    let onDecrement: () -> Void
    let onIncrement: () -> Void
    let onTapValue: () -> Void
    var body: some View {
        HStack(spacing: 0) {
            stepButton("minus", label: decrementLabel, action: onDecrement)
                .disabled(!canDecrement)
                .opacity(canDecrement ? 1 : 0.4)
            Button(action: onTapValue) {
                Text(value)
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(NeoGymTheme.text)
                    .fixedSize()
                    .frame(minWidth: NeoGymTheme.minimumTapTarget, minHeight: NeoGymTheme.minimumTapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(accessibilityName)
            .accessibilityValue(value)
            .accessibilityHint("Opens the set editor")
            stepButton("plus", label: incrementLabel, action: onIncrement)
        }
        .background(RoundedRectangle(cornerRadius: NeoGymTheme.radiusSM, style: .continuous).fill(NeoGymTheme.background))
        .accessibilityElement(children: .contain)
    }

    private func stepButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(NeoGymTheme.text)
                .frame(minWidth: NeoGymTheme.minimumTapTarget, minHeight: NeoGymTheme.minimumTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label)
    }
}
