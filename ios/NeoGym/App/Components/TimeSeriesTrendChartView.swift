import NeoGymKit
import SwiftUI

enum TimeSeriesChartPeriod: String, CaseIterable, Identifiable {
    case last7Days
    case last14Days
    case last30Days
    case last8Weeks
    case last90Days
    case last180Days
    case custom

    var id: String { rawValue }

    var label: String {
        switch self {
        case .last7Days: "Last 7d"
        case .last14Days: "Last 14d"
        case .last30Days: "Last 30d"
        case .last8Weeks: "Last 8 weeks"
        case .last90Days: "Last 90d"
        case .last180Days: "Last 180d"
        case .custom: "Custom…"
        }
    }

    var days: Int? {
        switch self {
        case .last7Days: 7
        case .last14Days: 14
        case .last30Days: 30
        case .last8Weeks: nil
        case .last90Days: 90
        case .last180Days: 180
        case .custom: nil
        }
    }
}

/// A Period menu above one chart, or above several stacked panels that share
/// it (Consumed above Net). Changing the period filters every panel.
struct TimeSeriesTrendChartView: View {
    let panels: [TimeSeriesChartPanel]
    var maxRenderedPoints = 64
    var maxPointMarkers = 31
    /// Height of the plot and inline dates; inspection and legend grow below.
    var plotHeight: CGFloat
    var showsSessionTime: Bool
    /// False if the parent supplies already-clipped points from the last successfully loaded range.
    var filtersToSelectedRange: Bool
    var onVisibleRangeChange: ((Date, Date) -> Void)?

    @State private var selection: TimeSeriesPeriodSelection

    init(
        series: [TimeSeriesChartSeries],
        maxRenderedPoints: Int = 64,
        maxPointMarkers: Int = 31,
        plotHeight: CGFloat = 194,
        emptyMessage: String = "No data in this range.",
        accessibilityLabel: String = "Time series chart",
        accessibilityValue: String? = nil,
        initialPeriod: TimeSeriesChartPeriod = .last90Days,
        now: Date = AppClock.now(),
        calendar: Calendar = AppClock.calendar,
        showsSessionTime: Bool = false,
        onVisibleRangeChange: ((Date, Date) -> Void)? = nil
    ) {
        self.init(
            panels: [TimeSeriesChartPanel(
                id: "chart",
                series: series,
                emptyMessage: emptyMessage,
                accessibilityLabel: accessibilityLabel,
                accessibilityValue: accessibilityValue
            )],
            maxRenderedPoints: maxRenderedPoints,
            maxPointMarkers: maxPointMarkers,
            plotHeight: plotHeight,
            initialPeriod: initialPeriod,
            now: now,
            calendar: calendar,
            showsSessionTime: showsSessionTime,
            onVisibleRangeChange: onVisibleRangeChange
        )
    }

    init(
        panels: [TimeSeriesChartPanel],
        maxRenderedPoints: Int = 64,
        maxPointMarkers: Int = 31,
        plotHeight: CGFloat = 194,
        initialPeriod: TimeSeriesChartPeriod = .last90Days,
        now: Date = AppClock.now(),
        calendar: Calendar = AppClock.calendar,
        filtersToSelectedRange: Bool = true,
        showsSessionTime: Bool = false,
        onVisibleRangeChange: ((Date, Date) -> Void)? = nil
    ) {
        self.panels = panels
        self.maxRenderedPoints = maxRenderedPoints
        self.maxPointMarkers = maxPointMarkers
        self.plotHeight = plotHeight
        self.showsSessionTime = showsSessionTime
        self.filtersToSelectedRange = filtersToSelectedRange
        self.onVisibleRangeChange = onVisibleRangeChange
        _selection = State(initialValue: TimeSeriesPeriodSelection(period: initialPeriod, now: now, calendar: calendar))
    }

    private var dateRange: Range<Date> { selection.range() }

    private func filtered(_ series: [TimeSeriesChartSeries]) -> [TimeSeriesChartSeries] {
        guard filtersToSelectedRange else { return series }
        let range = dateRange
        return series.map { $0.filtered { range.contains($0.date) } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TimeSeriesPeriodPicker(selection: $selection)
            ForEach(panels) { panel in
                VStack(alignment: .leading, spacing: NeoGymTheme.spacingXS) {
                    if let title = panel.title {
                        Text(title)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(NeoGymTheme.text)
                            .padding(.top, NeoGymTheme.spacingXXS)
                            .accessibilityAddTraits(.isHeader)
                    }
                    TimeSeriesChartView(
                        series: filtered(panel.series),
                        maxRenderedPoints: maxRenderedPoints,
                        maxPointMarkers: maxPointMarkers,
                        plotHeight: plotHeight,
                        showsSessionTime: showsSessionTime,
                        centerZero: panel.centerZero,
                        emptyMessage: panel.emptyMessage,
                        accessibilityLabel: panel.accessibilityLabel,
                        accessibilityValue: panel.accessibilityValue
                    )
                }
            }
        }
        .onAppear(perform: notifyVisibleRangeChange)
        .onChange(of: selection.period) { _, _ in notifyVisibleRangeChange() }
        .onChange(of: selection.customStart) { _, _ in notifyVisibleRangeChange() }
        .onChange(of: selection.customEnd) { _, _ in notifyVisibleRangeChange() }
        .onChange(of: AppClock.calendar.startOfDay(for: AppClock.now())) { _, _ in notifyVisibleRangeChange() }
    }

    private func notifyVisibleRangeChange() {
        let range = dateRange
        onVisibleRangeChange?(range.lowerBound, range.upperBound)
    }
}

struct TimeSeriesPeriodPicker: View {
    @Binding var selection: TimeSeriesPeriodSelection

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Period")
                    .font(.caption.weight(.semibold))
                    .textCase(.uppercase)
                    .foregroundColor(NeoGymTheme.textSecondary)
                Spacer()
                Picker("Period", selection: $selection.period) {
                    ForEach(TimeSeriesChartPeriod.allCases) { option in
                        Text(option.label).tag(option)
                    }
                }
                .pickerStyle(.menu)
            }

            if selection.period == .custom {
                AdaptiveRow {
                    DatePicker("From", selection: $selection.customStart, displayedComponents: .date)
                    DatePicker("To", selection: $selection.customEnd, displayedComponents: .date)
                }
                .datePickerStyle(.compact)
                .font(.caption)
            }
        }
    }
}

struct TimeSeriesPeriodSelection {
    var period: TimeSeriesChartPeriod
    var customStart: Date
    var customEnd: Date

    init(period: TimeSeriesChartPeriod, now: Date = AppClock.now(), calendar: Calendar = AppClock.calendar) {
        self.period = period
        customStart = calendar.date(byAdding: .day, value: -30, to: now) ?? now
        customEnd = now
    }

    func range(now: Date = AppClock.now(), calendar: Calendar = AppClock.calendar) -> Range<Date> {
        if period == .last8Weeks, let currentWeek = calendar.dateInterval(of: .weekOfYear, for: now) {
            let start = calendar.date(byAdding: .weekOfYear, value: -7, to: currentWeek.start) ?? currentWeek.start
            return start..<currentWeek.end
        }
        if let days = period.days {
            let end = calendar.startOfDay(for: now)
            let endExclusive = calendar.dateInterval(of: .day, for: end)?.end ?? now
            let start = calendar.date(byAdding: .day, value: -days + 1, to: end) ?? end
            return start..<endExclusive
        }

        let startDay = calendar.startOfDay(for: customStart)
        let endDay = calendar.startOfDay(for: customEnd)
        let start = min(startDay, endDay)
        let inclusiveEnd = max(startDay, endDay)
        let endExclusive = calendar.dateInterval(of: .day, for: inclusiveEnd)?.end ?? inclusiveEnd
        return start..<endExclusive
    }
}

extension TimeSeriesChartView {
    /// The visible series' spoken summary: lowest, highest, average and latest
    /// over complete periods, then today's or this week's value so far
    /// (`ChartAccessibilitySummary`).
    var defaultAccessibilityValue: String {
        let formatter = Self.accessibilityDateFormatter
        return ChartAccessibilitySummary.text(
            for: effectiveVisibleSeries.map { singleSeries in
                ChartAccessibilitySummary.Series(
                    name: singleSeries.name,
                    points: singleSeries.points.map {
                        ChartAccessibilitySummary.Point(date: $0.date, value: $0.value, isPartial: $0.isPartial)
                    },
                    unit: singleSeries.periodUnit,
                    isRollingAverage: singleSeries.isRollingAverage,
                    format: singleSeries.valueFormatter
                )
            },
            formatDate: formatter.string(from:)
        )
    }

    static var accessibilityDateFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }
}
