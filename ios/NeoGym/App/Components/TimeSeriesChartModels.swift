import NeoGymKit
import SwiftUI

struct TimeSeriesChartDataPoint: Identifiable, Equatable {
    let id: String
    let date: Date
    let value: Double
    /// Today's (or this week's) value so far: an open dot joined to the line
    /// by a dashed segment.
    var isPartial = false
    /// A discontinuous series only joins points in the same segment.
    var segment: Int?
    var detail: String?
}

enum TimeSeriesChartSeriesStyle {
    /// A solid 2.5 pt line (a 7-day average, weekly volume, sets).
    case line
    /// Daily readings under their average: a thin half-opacity line with dots.
    case readings
}

enum TimeSeriesChartAxis: String, Hashable {
    case left
    case right
}

struct TimeSeriesChartSeries: Identifiable {
    let id: String
    let name: String
    let color: Color
    let style: TimeSeriesChartSeriesStyle
    let axis: TimeSeriesChartAxis
    /// Keeps zero on the value axis: counts and energy start at 0, and
    /// signed series (net calories) show where they cross it.
    let includesZero: Bool
    let points: [TimeSeriesChartDataPoint]
    /// Formats values in callouts and spoken summaries.
    let valueFormatter: (Double) -> String
    /// The axis labels' notation; durations match `valueFormatter`'s m:ss.
    let axisFormat: ChartAxisValueFormat
    /// A day or a week per point; names a partial last point in the spoken
    /// summary ("Today so far", "This week so far").
    let periodUnit: ChartAccessibilitySummary.PeriodUnit
    /// A 7-day average line: the spoken summary gives its lowest, highest and
    /// latest, not an average of averages.
    let isRollingAverage: Bool

    init(
        id: String,
        name: String,
        color: Color,
        style: TimeSeriesChartSeriesStyle = .line,
        axis: TimeSeriesChartAxis = .left,
        includesZero: Bool = false,
        points: [TimeSeriesChartDataPoint],
        valueFormatter: @escaping (Double) -> String = { String(format: "%.1f", $0) },
        axisFormat: ChartAxisValueFormat = .number,
        periodUnit: ChartAccessibilitySummary.PeriodUnit = .day,
        isRollingAverage: Bool = false
    ) {
        self.id = id
        self.name = name
        self.color = color
        self.style = style
        self.axis = axis
        self.includesZero = includesZero
        self.points = points.sorted { $0.date < $1.date }
        self.valueFormatter = valueFormatter
        self.axisFormat = axisFormat
        self.periodUnit = periodUnit
        self.isRollingAverage = isRollingAverage
    }

    /// The same series keeping only the points that pass `isIncluded`.
    func filtered(_ isIncluded: (TimeSeriesChartDataPoint) -> Bool) -> TimeSeriesChartSeries {
        TimeSeriesChartSeries(
            id: id, name: name, color: color, style: style, axis: axis, includesZero: includesZero,
            points: points.filter(isIncluded), valueFormatter: valueFormatter, axisFormat: axisFormat,
            periodUnit: periodUnit, isRollingAverage: isRollingAverage
        )
    }
}

/// One chart under a shared Period menu, such as Consumed above Net.
struct TimeSeriesChartPanel: Identifiable {
    let id: String
    var title: String?
    let series: [TimeSeriesChartSeries]
    var emptyMessage = "No data in this range."
    var accessibilityLabel = "Time series chart"
    var accessibilityValue: String?
}

/// An explicit local-date plot with inspectable points instead of a floating callout.
struct LocalDatePlot {
    let days: ClosedRange<Date>
    let height: CGFloat
    let units: [TimeSeriesChartAxis: String]
    var alignAveragesOnSharedDay = false
    var showsZero = false
    /// A shared date control draws a cursor even on a date with no point.
    var inspectedDay: Date?
}

/// One value axis: which side, and its rounded `ChartAxisScale`. Labels are
/// bare numbers (durations in m:ss) in the secondary text colour, whatever
/// the series colour.
struct ChartAxisDescriptor {
    let axis: TimeSeriesChartAxis
    let scale: ChartAxisScale
}

struct PlottedChartPoint: Identifiable {
    let id: String
    let seriesName: String
    let color: Color
    let point: TimeSeriesChartDataPoint
    let formattedValue: String
    let position: CGPoint
}

let timeSeriesChartCalloutDateFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.dateStyle = .medium
    formatter.timeStyle = .none
    return formatter
}()

/// Day and short month ("18 Sep", or the locale's order).
let timeSeriesChartAxisDateFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.setLocalizedDateFormatFromTemplate("d MMM")
    return formatter
}()
