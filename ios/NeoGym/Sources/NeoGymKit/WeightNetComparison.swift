import Foundation

/// Pair Body’s weekly weight change with the existing Net average, through yesterday.
public struct WeightNetTrend: Sendable {
    public let days: ClosedRange<String>
    public let weight: [BodyWeeklyChangePoint]
    public let net: [CalorieTrend.Point]

    public init(
        today: String, dayCount: Int, measurements: [BodyMeasurementChartPoint], netAverage: [CalorieTrend.Point],
        calendar: Calendar = AppClock.calendar
    ) {
        let start = IntakeGrouping.addLocalDateDays(today, days: -max(dayCount, 1), calendar: calendar)
        let end = IntakeGrouping.addLocalDateDays(today, days: -1, calendar: calendar)
        days = start...end
        let warmup = IntakeGrouping.addLocalDateDays(start, days: -13, calendar: calendar)
        let summary = BodyTrendSummary(
            points: measurements.filter { $0.measuredOn >= warmup }, today: end, calendar: calendar
        )
        weight = summary.weight.weeklyChange(from: start, through: end, calendar: calendar)
        net = netAverage.filter { $0.day >= start && $0.day <= end }
    }
}
