import Foundation

public struct BodyWeeklyChangePoint: Equatable, Sendable {
    public let day: String
    public let value: Double
    public let currentCount: Int
    public let priorCount: Int
    /// Successive readings share a segment if both comparisons have at least two readings per window.
    public let segment: Int

    public var coverage: String {
        "Recent: \(Self.readings(currentCount)) · Prior: \(Self.readings(priorCount))"
    }

    private static func readings(_ count: Int) -> String {
        "\(count) \(count == 1 ? "reading" : "readings")"
    }
}

extension BodyMetricTrend {
    /// The difference between consecutive seven-local-date means at each reading.
    /// Missing windows are absent; a single-reading week is plotted as an isolated dot.
    public func weeklyChange(
        from start: String, through end: String, calendar: Calendar = AppClock.calendar
    ) -> [BodyWeeklyChangePoint] {
        let warmup = IntakeGrouping.addLocalDateDays(start, days: -13, calendar: calendar)
        let candidates = readings.filter { $0.day >= warmup && $0.day <= end }
        var points: [BodyWeeklyChangePoint] = []
        var prior = 0
        var current = 0
        var previousIndex: Int?
        for (index, reading) in candidates.enumerated() where reading.day >= start {
            let recentStart = IntakeGrouping.addLocalDateDays(reading.day, days: -6, calendar: calendar)
            let priorStart = IntakeGrouping.addLocalDateDays(reading.day, days: -13, calendar: calendar)
            while candidates[current].day < recentStart { current += 1 }
            while candidates[prior].day < priorStart { prior += 1 }
            guard current > prior else { continue }
            let currentCount = index - current + 1
            let priorCount = current - prior
            // At most seven daily rows per window; no history-long sum to drift.
            let value = Self.average(candidates[current...index]) - Self.average(candidates[prior..<current])
            var segment = index
            // An unmeasured date is not a gap, but a skipped comparison breaks the line.
            if let previous = points.last,
               previousIndex == index - 1,
               min(previous.currentCount, previous.priorCount, currentCount, priorCount) > 1 {
                segment = previous.segment
            }
            points.append(BodyWeeklyChangePoint(
                day: reading.day, value: abs(value) < 1e-10 ? 0 : value,
                currentCount: currentCount, priorCount: priorCount, segment: segment
            ))
            previousIndex = index
        }
        return points
    }

    private static func average(_ readings: ArraySlice<BodyReading>) -> Double {
        readings.reduce(0) { $0 + $1.value } / Double(readings.count)
    }
}
