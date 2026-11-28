import NeoGymKit
import SwiftUI

struct ProgressWeightNetComparison: View {
    @ObservedObject var bodyModel: BodyMeasurementsListViewModel
    @ObservedObject var calorieModel: NutritionCalorieHistoryViewModel
    let today: String
    let retryCalories: () async -> Void
    let onSeeAll: (ProgressSection) -> Void

    @State private var selectedDay: String?
    @ScaledMetric(relativeTo: .caption2) private var plotHeight = 126.0

    var body: some View {
        let comparison = WeightNetComparison(
            today: today, measurements: bodyModel.trendData.points, calories: calorieModel.trend(today: today),
            completeNetRange: calorieModel.completeNetRange(today: today)
        )
        let lastIndex = comparison.days.count - 1
        let index = selectedDay.flatMap { comparison.days.firstIndex(of: $0) } ?? lastIndex
        let day = comparison.days[index]
        VStack(alignment: .leading, spacing: NeoGymTheme.spacingSM) {
            inspector(comparison, index: index, day: day)
            if let from = DateOnly.parse(comparison.days[0]), let through = DateOnly.parse(comparison.days[lastIndex]),
               let date = DateOnly.parse(day) {
                weightPanel(comparison, domain: from...through, date: date)
                netPanel(comparison, domain: from...through, date: date)
            }
        }
    }

    private func inspector(_ comparison: WeightNetComparison, index: Int, day: String) -> some View {
        let lastIndex = comparison.days.count - 1
        let dateLabel = DateOnly.formatLong(day)
        let inspection = comparison.inspect(day)
        let weight = weightText(inspection.weight)
        let net = netText(inspection)
        return VStack(alignment: .leading, spacing: NeoGymTheme.spacingXS) {
            Text("30 local dates through yesterday · \(DateOnly.formatShort(comparison.days[0])) – \(DateOnly.formatShort(comparison.days[lastIndex]))")
            Text("Compare timing and direction only. Each plot has its own dashed zero line; gaps mean no value. Logged Net doesn't explain or predict weight change.")
            HStack(spacing: NeoGymTheme.spacingXS) {
                stepDate(-1, index: index, days: comparison.days)
                Slider(value: Binding(
                    get: { Double(index) },
                    set: { selectedDay = comparison.days[Int($0.rounded())] }
                ), in: 0...Double(lastIndex), step: 1)
                .accessibilityLabel("Comparison date")
                .accessibilityValue("\(dateLabel). Weight: \(weight). Logged Net: \(net)")
                stepDate(1, index: index, days: comparison.days)
            }
            Text(dateLabel)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(NeoGymTheme.text)
                .accessibilityIdentifier("comparison-selected-date")
            Text("Weight: \(weight)")
                .accessibilityIdentifier("comparison-selected-weight")
            Text("Logged Net: \(net)")
                .accessibilityIdentifier("comparison-selected-net")
        }
        .font(.footnote)
        .monospacedDigit()
        .foregroundStyle(NeoGymTheme.textSecondary)
        .padding(NeoGymTheme.spacingMD)
        .cardSurface()
    }

    private func stepDate(_ step: Int, index: Int, days: [String]) -> some View {
        let target = index + step
        return Button {
            selectedDay = days[target]
        } label: {
            Image(systemName: step < 0 ? "chevron.left" : "chevron.right")
                .frame(width: NeoGymTheme.minimumTapTarget, height: NeoGymTheme.minimumTapTarget)
                .contentShape(Rectangle())
        }
        .disabled(!days.indices.contains(target))
        .accessibilityLabel(step < 0 ? "Previous comparison date" : "Next comparison date")
    }

    private func weightPanel(_ comparison: WeightNetComparison, domain: ClosedRange<Date>, date: Date) -> some View {
        let points = comparison.weight.compactMap { point in
            DateOnly.parse(point.day).map {
                TimeSeriesChartDataPoint(id: point.day, date: $0, value: point.value, segment: point.segment)
            }
        }
        return OverviewCard(title: "Body") { onSeeAll(.body) } content: {
            panelTitle("Weight · weekly change (kg)")
            loadState(bodyModel.state, label: "body measurements") { await bodyModel.load() }
            if bodyModel.state.value != nil {
                comparisonChart(
                    title: "Weight weekly change in kilograms", unit: "kg", color: NeoGymTheme.chart1,
                    points: points, domain: domain, date: date, format: Self.weightFormat,
                    emptyMessage: "No comparable weight readings in this period."
                )
            }
            note("Recent 7-day average minus the prior 7-day average, using weigh-ins only.")
        }
    }

    private func netPanel(_ comparison: WeightNetComparison, domain: ClosedRange<Date>, date: Date) -> some View {
        let points = comparison.net.compactMap { point in
            DateOnly.parse(point.day).map {
                TimeSeriesChartDataPoint(id: point.day, date: $0, value: point.value, segment: point.segment)
            }
        }
        return OverviewCard(title: "Energy") { onSeeAll(.energy) } content: {
            panelTitle("Logged Net · 7-day avg (kcal/day)")
            loadState(calorieModel.state, label: "calories", retry: retryCalories)
            if calorieModel.state.value != nil {
                comparisonChart(
                    title: "Logged Net 7-day average in kilocalories per day", unit: nil, color: NeoGymTheme.chart2,
                    points: points, domain: domain, date: date, format: Self.netFormat,
                    emptyMessage: "No dates with food and energy in this period.", rolling: true
                )
                if let latest = comparison.net.last {
                    note("Latest window: \(coverage(latest))")
                }
                if let through = comparison.netRange?.upperBound, through < comparison.days.last ?? today {
                    note("Saved Net history is eligible through \(DateOnly.formatShort(through)); newer dates are outside that history.")
                }
            }
            note("Uses positive logged food and recorded burn. Coverage is not completeness; a missing burn component counts as zero.")
        }
    }

    private func comparisonChart(
        title: String, unit: String?, color: Color, points: [TimeSeriesChartDataPoint],
        domain: ClosedRange<Date>, date: Date, format: @escaping (Double) -> String, emptyMessage: String, rolling: Bool = false
    ) -> some View {
        TimeSeriesChartView(
            series: [TimeSeriesChartSeries(
                id: title, name: title, color: color, includesZero: true, points: points,
                valueFormatter: format, isRollingAverage: rolling
            )], showsLegend: false, emptyMessage: emptyMessage, accessibilityLabel: title,
            localDatePlot: LocalDatePlot(
                days: domain, height: plotHeight, units: unit.map { [.left: $0] } ?? [:],
                showsZero: true, inspectedDay: date
            )
        )
    }

    @ViewBuilder
    private func loadState<Value>(_ state: Loadable<Value>, label: String, retry: @escaping () async -> Void) -> some View {
        if let message = state.errorMessage {
            note("Couldn't load \(label): \(message)")
            Button("Retry \(label)") { Task { await retry() } }
                .frame(minHeight: NeoGymTheme.minimumTapTarget)
        } else if state.value == nil {
            ProgressView("Loading \(label)…")
        }
    }

    private func panelTitle(_ title: String) -> some View {
        Text(title).font(.subheadline.weight(.semibold)).accessibilityAddTraits(.isHeader)
    }

    private func note(_ message: String) -> some View {
        Text(message).font(.footnote).foregroundStyle(NeoGymTheme.textSecondary)
    }

    private func weightText(_ point: BodyWeeklyChangePoint?) -> String {
        if let point { return "\(Self.weightFormat(point.value)) · \(point.coverage)" }
        if bodyModel.state.value != nil { return "No comparable weight reading on this date." }
        return bodyModel.state.errorMessage == nil ? "Loading…" : "Unavailable."
    }

    private func netText(_ inspection: WeightNetComparison.Inspection) -> String {
        if let point = inspection.net { return "\(Self.netFormat(point.value)) · \(coverage(point))" }
        if inspection.netOutsideHistory { return "Outside loaded Net history." }
        if calorieModel.state.value != nil { return "No matched food and energy on this date." }
        return calorieModel.state.errorMessage == nil ? "Loading…" : "Unavailable."
    }

    private func coverage(_ point: WeightNetComparison.NetPoint) -> String {
        "\(point.dates) of 7 dates with food and energy · through \(DateOnly.formatShort(point.day))"
    }

    private static func weightFormat(_ value: Double) -> String { "\(MetricFormat.signedDecimal(value)) kg" }
    private static func netFormat(_ value: Double) -> String { "\(MetricFormat.signedWhole(value)) kcal/day" }
}
