import NeoGymKit
import SwiftUI

struct ExerciseSummaryCard: View {
    let exercise: ExerciseDetailModel
    let storageBaseURL: URL
    let startError: String?

    var body: some View {
        SectionShell(title: exercise.name, subtitle: ExerciseFormatters.enumValue(exercise.primaryMuscleGroup)) {
            VStack(alignment: .leading, spacing: 14) {
                muscleBadges
                if let startError {
                    Text(startError)
                        .font(.caption)
                        .foregroundStyle(NeoGymTheme.destructive)
                }

                AlternatingStorageImageView(
                    urls: [
                        URL.nhostStorageFile(baseURL: storageBaseURL, fileId: exercise.image1FileId),
                        URL.nhostStorageFile(baseURL: storageBaseURL, fileId: exercise.image2FileId)
                    ].compactMap { $0 },
                    privateImages: !exercise.isPublic
                )
                ExerciseAttributesView(exercise: exercise)
                ExerciseInstructionsView(instructions: exercise.instructions)
                if exercise.strength?.doubleWeight == true {
                    Text("Two-handed: recorded weight is per side; total volume doubles for session totals.")
                        .font(.caption)
                        .foregroundColor(NeoGymTheme.textSecondary)
                        .padding(NeoGymTheme.spacingSM)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .cardSurface(
                            cornerRadius: NeoGymTheme.radiusMD,
                            fill: NeoGymTheme.inset
                        )
                }
            }
        }
    }

    private var muscleBadges: some View {
        ExerciseFlowLayout(spacing: 8) {
            BadgeText(ExerciseFormatters.enumValue(exercise.primaryMuscleGroup), prominent: true)
            ForEach(exercise.secondaryMuscleGroups, id: \.muscleGroup) { muscle in
                BadgeText(ExerciseFormatters.enumValue(muscle.muscleGroup))
            }
            BadgeText(exercise.isPublic ? "Public" : "Mine", systemImage: exercise.isPublic ? "globe" : "person")
            if exercise.strength?.doubleWeight == true {
                BadgeText("Two-handed")
            }
        }
    }
}

private struct ExerciseAttributesView: View {
    let exercise: ExerciseDetailModel

    var body: some View {
        let attributes = [
            ("Level", exercise.level),
            ("Category", exercise.category),
            ("Equipment", exercise.equipment),
            ("Force", exercise.strength?.force),
            ("Mechanic", exercise.strength?.mechanic)
        ].compactMap { label, value -> (String, String)? in
            guard let value else { return nil }
            return (label, ExerciseFormatters.enumValue(value))
        }

        if !attributes.isEmpty {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(attributes, id: \.0) { label, value in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(label)
                            .font(.caption2.weight(.semibold))
                            .textCase(.uppercase)
                            .foregroundColor(NeoGymTheme.textSecondary)
                        Text(value)
                            .font(.caption.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(NeoGymTheme.spacingSM)
                    .cardSurface(
                        cornerRadius: NeoGymTheme.radiusMD,
                        fill: NeoGymTheme.inset
                    )
                }
            }
        }
    }
}

private struct ExerciseInstructionsView: View {
    let instructions: [String]

    var body: some View {
        if instructions.isEmpty {
            Text("No instructions yet.")
                .font(.subheadline.italic())
                .foregroundColor(NeoGymTheme.textSecondary)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(instructions.enumerated()), id: \.offset) { index, instruction in
                    HStack(alignment: .top, spacing: 8) {
                        Text("\(index + 1).")
                            .font(.subheadline.monospacedDigit())
                            .foregroundColor(NeoGymTheme.textSecondary)
                        Text(instruction)
                            .font(.subheadline)
                            .foregroundColor(NeoGymTheme.textSecondary)
                    }
                }
            }
        }
    }
}

struct StrengthProgressSummary: View {
    let points: [StrengthProgressPoint]
    let doubleWeight: Bool

    var body: some View {
        if points.isEmpty {
            EmptyProgressCard(message: "Log a session to start tracking progress.")
        } else {
            let latest = points[points.count - 1]
            SectionShell(title: "Progress", subtitle: "\(points.count) session\(points.count == 1 ? "" : "s")") {
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        ProgressMetricCard(
                            title: "Volume",
                            value: "\(Int(latest.volume.rounded()).formatted()) kg",
                            delta: deltaText(\.volume)
                        )
                        ProgressMetricCard(
                            title: "Est. 1RM",
                            value: String(format: "%.1f kg", latest.oneRepMax),
                            delta: deltaText(\.oneRepMax)
                        )
                    }
                    TimeSeriesTrendChartView(
                        series: strengthChartSeries,
                        emptyMessage: "No progress in this period.",
                        accessibilityLabel: "Strength progress chart",
                        initialPeriod: .last90Days,
                        showsSessionTime: true
                    )
                    Text(doubleWeight ? "Volume doubles per-side weight." : "Volume is weight × reps across all sets.")
                        .font(.caption)
                        .foregroundColor(NeoGymTheme.textSecondary)
                }
            }
        }
    }

    private var strengthChartSeries: [TimeSeriesChartSeries] {
        [
            TimeSeriesChartSeries(
                id: "volume",
                name: "Volume",
                color: NeoGymTheme.chart1,
                points: points.map { point in
                    TimeSeriesChartDataPoint(
                        id: "\(point.date.timeIntervalSince1970)-volume",
                        date: point.date,
                        value: point.volume
                    )
                },
                axisUnit: "kg", valueFormatter: { "\(Int($0.rounded()).formatted()) kg" }
            ),
            TimeSeriesChartSeries(
                id: "one-rep-max",
                name: "Est. 1RM",
                color: NeoGymTheme.chart2,
                // A separate axis, aligned with volume at the first shared session.
                axis: .right,
                points: points.map { point in
                    TimeSeriesChartDataPoint(
                        id: "\(point.date.timeIntervalSince1970)-one-rep-max",
                        date: point.date,
                        value: point.oneRepMax
                    )
                },
                axisUnit: "kg", valueFormatter: { String(format: "%.1f kg", $0) }
            )
        ]
    }

    private func deltaText(_ keyPath: KeyPath<StrengthProgressPoint, Double>) -> String? {
        guard points.count >= 2 else { return nil }
        let current = points[points.count - 1][keyPath: keyPath]
        let previous = points[points.count - 2][keyPath: keyPath]
        guard previous != 0 else { return nil }
        let pct = (current - previous) / previous * 100
        return String(format: "%+.1f%%", pct)
    }
}

struct CardioProgressSummary: View {
    let points: [CardioProgressPoint]
    let primary: CardioMetricSpec

    var body: some View {
        if points.isEmpty {
            EmptyProgressCard(message: "Log a session to start tracking progress.")
        } else {
            let latest = points[points.count - 1]
            let caption = CardioMetricsSchemaHelpers.aggregation(for: primary.format) == .average
                ? "average across entries"
                : "total across entries"
            SectionShell(title: "\(primary.label) per session", subtitle: caption) {
                VStack(spacing: 12) {
                    ProgressMetricCard(
                        title: primary.label,
                        value: CardioMetricsSchemaHelpers.formatMetricValue(latest.value, spec: primary),
                        delta: deltaText
                    )
                    TimeSeriesTrendChartView(
                        series: cardioChartSeries,
                        emptyMessage: "No progress in this period.",
                        accessibilityLabel: "\(primary.label) progress chart",
                        initialPeriod: .last90Days,
                        showsSessionTime: true
                    )
                }
            }
        }
    }

    private var cardioChartSeries: [TimeSeriesChartSeries] {
        [
            TimeSeriesChartSeries(
                id: primary.key,
                name: primary.label,
                color: NeoGymTheme.chart1,
                points: points.map { point in
                    TimeSeriesChartDataPoint(
                        id: "\(point.date.timeIntervalSince1970)-\(primary.key)",
                        date: point.date,
                        value: point.value
                    )
                },
                axisUnit: primary.format == .durationSeconds ? "" : primary.unit, valueFormatter: { CardioMetricsSchemaHelpers.formatMetricValue($0, spec: primary) },
                axisFormat: primary.format == .durationSeconds ? .durationSeconds : .number
            )
        ]
    }

    private var deltaText: String? {
        guard points.count >= 2 else { return nil }
        let current = points[points.count - 1].value
        let previous = points[points.count - 2].value
        guard previous != 0 else { return nil }
        return String(format: "%+.1f%%", (current - previous) / previous * 100)
    }
}

struct StrengthHistoryList: View {
    let entries: [ExerciseHistoryEntry]
    let doubleWeight: Bool
    let exerciseName: String

    var body: some View {
        HistorySection(count: entries.count) {
            ForEach(entries) { entry in
                VStack(alignment: .leading, spacing: 8) {
                    HistoryHeader(entry: entry, fallbackName: exerciseName)
                    let totalReps = entry.workoutSessionStrengthSets.reduce(0) { $0 + $1.reps }
                    let topWeight = entry.workoutSessionStrengthSets.map(\.weight).max() ?? 0
                    Text(strengthHistorySummary(entry: entry, totalReps: totalReps, topWeight: topWeight))
                        .font(.caption)
                        .foregroundColor(NeoGymTheme.textSecondary)
                    ExerciseFlowLayout(spacing: 6) {
                        ForEach(entry.workoutSessionStrengthSets) { set in
                            BadgeText(strengthSetSummary(set))
                        }
                    }
                }
                .historyRowStyle()
            }
        }
    }

    private func strengthHistorySummary(
        entry: ExerciseHistoryEntry,
        totalReps: Int,
        topWeight: Double
    ) -> String {
        let base = "\(entry.workoutSessionStrengthSets.count) sets · \(totalReps) reps"
        guard topWeight > 0 else { return base }
        let sideLabel = doubleWeight ? "/side" : ""
        return base + " · top \(topWeight.formatted())\(sideLabel) kg"
    }

    private func strengthSetSummary(_ set: ExerciseStrengthSet) -> String {
        let weight = set.weight == 0 ? "BW" : "\(set.weight.formatted()) kg"
        return "\(set.setNumber). \(weight) × \(set.reps)"
    }
}

struct CardioHistoryList: View {
    let entries: [ExerciseHistoryEntry]
    let schema: CardioMetricsSchema
    let exerciseName: String

    var body: some View {
        let specs = CardioMetricsSchemaHelpers.iterateMetrics(schema)
        HistorySection(count: entries.count) {
            ForEach(entries) { entry in
                VStack(alignment: .leading, spacing: 8) {
                    HistoryHeader(entry: entry, fallbackName: exerciseName)
                    Text("\(entry.workoutSessionCardioEntries.count) \(entryLabel(for: entry))")
                        .font(.caption)
                        .foregroundColor(NeoGymTheme.textSecondary)
                    ExerciseFlowLayout(spacing: 6) {
                        ForEach(entry.workoutSessionCardioEntries) { cardioEntry in
                            let values = specs.compactMap { spec -> String? in
                                guard let value = cardioEntry.metrics[spec.key] else { return nil }
                                return CardioMetricsSchemaHelpers.formatMetricValue(value, spec: spec)
                            }
                            BadgeText("\(cardioEntry.entryNumber). " + values.joined(separator: " · "))
                        }
                    }
                }
                .historyRowStyle()
            }
        }
    }

    private func entryLabel(for entry: ExerciseHistoryEntry) -> String {
        entry.workoutSessionCardioEntries.count == 1 ? "entry" : "entries"
    }
}

private struct HistorySection<Content: View>: View {
    let count: Int
    @ViewBuilder let content: Content

    var body: some View {
        if count == 0 {
            EmptyProgressCard(message: "You haven't logged this exercise yet.")
        } else {
            SectionShell(title: "History", subtitle: "\(count) session\(count == 1 ? "" : "s")") {
                VStack(spacing: 10) { content }
            }
        }
    }
}

private struct HistoryHeader: View {
    let entry: ExerciseHistoryEntry
    let fallbackName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.workoutSession.workout?.name ?? fallbackName)
                .font(.subheadline.weight(.semibold))
            if let date = entry.workoutSession.startedAtDate {
                Text(date.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption)
                    .foregroundColor(NeoGymTheme.textSecondary)
            }
        }
    }
}

private struct EmptyProgressCard: View {
    let message: String

    var body: some View {
        SectionShell(title: "Progress") {
            AppEmptyStateView(title: "No data yet", message: message, systemImage: "chart.line.uptrend.xyaxis")
        }
    }
}

struct CardioSchemaMissingCard: View {
    var body: some View {
        SectionShell(title: "Cardio metrics") {
            AppEmptyStateView(
                title: "Metrics schema missing",
                message: "This cardio exercise needs an admin-configured metrics schema before progress can be shown.",
                systemImage: "exclamationmark.triangle"
            )
        }
    }
}
