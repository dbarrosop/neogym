import Foundation

/// Display-only comparison over completed local dates. Each series keeps its
/// own observations and gaps, with no inferred values on the other series' dates.
public struct WeightNetComparison: Sendable {
    public static let dayCount = 30

    public struct NetPoint: Equatable, Sendable {
        public let day: String
        public let value: Double
        public let dates: Int
        public let segment: Int
    }

    public struct Inspection: Equatable, Sendable {
        public let weight: BodyWeeklyChangePoint?
        public let net: NetPoint?
        public let netOutsideHistory: Bool
    }

    public let days: [String]
    public let weight: [BodyWeeklyChangePoint]
    public let net: [NetPoint]
    /// Loaded eligibility bounds, independent of the last qualifying Net point.
    public let netRange: ClosedRange<String>?

    public init(
        today: String, measurements: [BodyMeasurementChartPoint], calories: CalorieTrend?,
        completeNetRange: ClosedRange<String>?, calendar: Calendar = AppClock.calendar
    ) {
        func localDate(_ offset: Int) -> String {
            IntakeGrouping.addLocalDateDays(today, days: offset, calendar: calendar)
        }
        let start = localDate(-Self.dayCount)
        let end = localDate(-1)
        days = (1...Self.dayCount).reversed().map { localDate(-$0) }
        let warmup = IntakeGrouping.addLocalDateDays(start, days: -13, calendar: calendar)
        let summary = BodyTrendSummary(
            points: measurements.filter { $0.measuredOn >= warmup }, today: end, calendar: calendar
        )
        let changes = summary.weight.weeklyChange(from: start, through: end, calendar: calendar)
        let weightSegments = Self.segments(changes.map(\.day), calendar: calendar, existing: changes.map(\.segment))
        weight = zip(changes, weightSegments).map { point, segment in
            BodyWeeklyChangePoint(
                day: point.day, value: point.value, currentCount: point.currentCount,
                priorCount: point.priorCount, segment: segment
            )
        }

        if let calories, let completeNetRange {
            let first = max(start, completeNetRange.lowerBound)
            let last = min(end, completeNetRange.upperBound)
            netRange = first <= last ? first...last : nil
            let points = calories.netAverage.filter { $0.day >= first && $0.day <= last }
            let segments = Self.segments(points.map(\.day), calendar: calendar)
            net = zip(points, segments).map { point, segment in
                NetPoint(day: point.day, value: point.value, dates: calories.netDateCounts[point.day] ?? 0, segment: segment)
            }
        } else {
            netRange = nil
            net = []
        }
    }

    public func inspect(_ day: String) -> Inspection {
        Inspection(
            weight: weight.first { $0.day == day }, net: net.first { $0.day == day },
            netOutsideHistory: netRange.map { !$0.contains(day) } ?? false
        )
    }

    private static func segments(_ days: [String], calendar: Calendar, existing: [Int]? = nil) -> [Int] {
        var segment = 0
        return days.indices.map { index in
            if index > 0 {
                let next = IntakeGrouping.addLocalDateDays(days[index - 1], days: 1, calendar: calendar)
                if next != days[index] || existing?[index] != existing?[index - 1] {
                    segment += 1
                }
            }
            return segment
        }
    }
}
