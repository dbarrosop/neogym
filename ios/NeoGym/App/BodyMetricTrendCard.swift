import NeoGymKit
import SwiftUI

/// One period for the levels and the weekly comparisons. The history list and
/// photo card remain outside this card and are not filtered by this selection.
struct BodyMetricTrendCard: View {
    let measurements: [BodyMeasurementChartPoint]

    @State private var mode = Mode.trend
    @State private var period = TimeSeriesPeriodSelection(period: .last30Days)
    @State private var now = AppClock.now()
    @Environment(\.scenePhase) private var scenePhase

    private enum Mode: String, CaseIterable {
        case trend = "Trend"
        case weeklyChange = "Weekly change"
    }

    var body: some View {
        let today = DateOnly.formatLocalISO(now)
        let summary = BodyTrendSummary(points: measurements.filter { $0.measuredOn <= today }, today: today)
        let range = dateDomain
        VStack(alignment: .leading, spacing: NeoGymTheme.spacingSM) {
            Text("Weight & body fat")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            TimeSeriesPeriodPicker(selection: $period)
            Picker("Body chart view", selection: $mode) {
                ForEach(Mode.allCases, id: \.self) { option in
                    Text(option.rawValue).tag(option)
                }
            }
            .pickerStyle(.segmented)
            if mode == .trend {
                levelChart(summary, range: range)
            } else {
                Text("Recent 7-day average minus the prior 7-day average, using recorded readings only. Gaps mean no comparison; dots can show weeks with just one reading.")
                    .font(.footnote)
                    .foregroundStyle(NeoGymTheme.textSecondary)
                weeklyChart(summary, range: range)
            }
        }
        .padding(NeoGymTheme.spacingMD)
        .cardSurface()
        .onChange(of: scenePhase) { _, phase in if phase == .active { now = AppClock.now() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            now = AppClock.now()
        }
    }

    private var dateDomain: ClosedRange<Date> {
        let calendar = AppClock.calendar
        let range = period.range(now: now, calendar: calendar)
        let lastDay = calendar.date(byAdding: .day, value: -1, to: range.upperBound) ?? range.lowerBound
        let end = period.period == .custom ? lastDay : min(lastDay, calendar.startOfDay(for: now))
        return range.lowerBound...max(range.lowerBound, end)
    }

    private func levelChart(_ summary: BodyTrendSummary, range: ClosedRange<Date>) -> some View {
        let weight = levelSeries(.weight, summary.weight, axis: .left, range: range)
        let hasWeight = !weight.isEmpty
        let fat = levelSeries(.bodyFat, summary.bodyFat, axis: hasWeight ? .right : .left, range: range)
        let paired = hasWeight && !fat.isEmpty
        let title = paired ? "Weight and body fat trend" : "\(hasWeight ? "Weight" : "Body fat") trend"
        return VStack(alignment: .leading, spacing: NeoGymTheme.spacingXS) {
            TimeSeriesChartView(
                series: weight + fat, maxRenderedPoints: .max, allowsSeriesToggling: false,
                emptyMessage: "No measurements in this period.", accessibilityLabel: title,
                localDatePlot: LocalDatePlot(days: range, height: 168, alignAveragesOnSharedDay: true)
            )
            if paired {
                Text("Separate scales; similar slopes don’t mean equal changes.")
                    .font(.footnote)
                    .foregroundStyle(NeoGymTheme.textSecondary)
            }
        }
    }

    private func levelSeries(
        _ kind: Metric, _ metric: BodyMetricTrend, axis: TimeSeriesChartAxis, range: ClosedRange<Date>
    ) -> [TimeSeriesChartSeries] {
        let readings = Self.points(metric.readings).filter { range.contains($0.date) }
        guard !readings.isEmpty else { return [] }
        let average = Self.points(metric.rollingAverage).filter { range.contains($0.date) }
        return [
            TimeSeriesChartSeries(
                id: "\(kind)-daily", name: "\(kind.title) · Daily", color: kind.color, style: .readings,
                axis: axis, points: readings, axisUnit: kind.unit, valueFormatter: kind.reading
            ),
            TimeSeriesChartSeries(
                id: "\(kind)-average", name: "\(kind.title) · 7-day avg", color: kind.color,
                axis: axis, points: average, axisUnit: kind.unit, valueFormatter: kind.average, isRollingAverage: true
            )
        ]
    }

    private func weeklyChart(_ summary: BodyTrendSummary, range: ClosedRange<Date>) -> some View {
        let start = DateOnly.formatLocalISO(range.lowerBound)
        let end = DateOnly.formatLocalISO(range.upperBound)
        let weight = Self.changePoints(summary.weight.weeklyChange(from: start, through: end))
        let fat = Self.changePoints(summary.bodyFat.weeklyChange(from: start, through: end))
        let hasWeight = !weight.isEmpty
        let hasFat = !fat.isEmpty
        let view = hasWeight && hasFat ? "Weight and body fat" : (hasWeight ? "Weight" : "Body fat")
        return VStack(alignment: .leading, spacing: NeoGymTheme.spacingXS) {
            TimeSeriesChartView(
                series: [
                    weeklySeries(.weight, weight, axis: .left),
                    weeklySeries(.bodyFat, fat, axis: hasWeight ? .right : .left)
                ],
                maxRenderedPoints: .max, allowsSeriesToggling: false,
                emptyMessage: "No comparable weeks in this period.",
                accessibilityLabel: "\(view) weekly change",
                localDatePlot: LocalDatePlot(days: range, height: 168, centerZero: true, zeroAxis: .left)
            )
            if hasWeight != hasFat {
                Text("No comparable weeks for \(hasWeight ? "body fat" : "weight") in this period.")
                    .font(.footnote)
                    .foregroundStyle(NeoGymTheme.textSecondary)
            }
        }
    }

    private func weeklySeries(
        _ kind: Metric, _ points: [TimeSeriesChartDataPoint], axis: TimeSeriesChartAxis
    ) -> TimeSeriesChartSeries {
        TimeSeriesChartSeries(
            id: "\(kind)-weekly", name: kind.title, color: kind.color, axis: axis, points: points,
            axisUnit: kind.changeUnit, valueFormatter: kind.change
        )
    }

    static func changePoints(_ changes: [BodyWeeklyChangePoint]) -> [TimeSeriesChartDataPoint] {
        changes.compactMap { point in
            DateOnly.parse(point.day).map {
                TimeSeriesChartDataPoint(id: point.day, date: $0, value: point.value, segment: point.segment, detail: point.coverage)
            }
        }
    }

    static func points(_ readings: [BodyReading]) -> [TimeSeriesChartDataPoint] {
        readings.compactMap { reading in
            DateOnly.parse(reading.day).map { TimeSeriesChartDataPoint(id: reading.day, date: $0, value: reading.value) }
        }
    }

    private enum Metric {
        case weight, bodyFat

        var title: String { self == .weight ? "Weight" : "Body fat" }
        var color: Color { self == .weight ? NeoGymTheme.chart1 : NeoGymTheme.chart2 }
        var unit: String { self == .weight ? "kg" : "%" }
        var changeUnit: String { self == .weight ? "kg" : "pp" }

        func reading(_ value: Double) -> String {
            let text = self == .weight ? MetricFormat.trimmed(value, digits: 2) : MetricFormat.decimal(value)
            return "\(text) \(unit)"
        }

        func average(_ value: Double) -> String { "\(MetricFormat.decimal(value)) \(unit)" }
        func change(_ value: Double) -> String { "\(MetricFormat.signedDecimal(value)) \(changeUnit)" }
    }
}
