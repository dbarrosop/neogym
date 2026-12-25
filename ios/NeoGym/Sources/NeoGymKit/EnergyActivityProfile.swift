import Foundation

/// Median remaining active kcal at each local hour boundary, including the next midnight.
/// Only this rolling summary leaves the watch, never the individual hourly buckets.
public struct EnergyActivityProfile: Codable, Equatable, Sendable {
    public static let historyDays = 28
    private static let minimumDays = 7
    public let profileOn: String
    public let dayCount: Int
    public let remainingKcal: [Double]

    public struct Hour: Sendable {
        public let start: Date
        public let kcal: Double

        public init(start: Date, kcal: Double) {
            self.start = start
            self.kcal = kcal
        }
    }

    public init?(hours: [Hour], now: Date, calendar: Calendar = .current) {
        let end = calendar.startOfDay(for: now)
        guard let start = calendar.date(byAdding: .day, value: -Self.historyDays, to: end) else { return nil }
        let curves = Self.dailyCurves(hours: hours, start: start, end: end, calendar: calendar)
        self.init(profileOn: DateOnly.formatLocalISO(end, calendar: calendar), curves: Array(curves.values))
    }

    static func dailyCurves(hours: [Hour], start: Date, end: Date, calendar: Calendar) -> [String: [Double]] {
        var days: [Date: [Double]] = [:]
        for hour in hours where hour.start >= start && hour.start < end {
            guard hour.kcal.isFinite, hour.kcal > 0 else { continue }
            // Combine both instances of a repeated hour; a skipped hour contributes nothing.
            let day = calendar.startOfDay(for: hour.start)
            let index = calendar.component(.hour, from: hour.start)
            days[day, default: Array(repeating: 0, count: 25)][index] += hour.kcal
        }
        var curves: [String: [Double]] = [:]
        for (day, buckets) in days {
            // Avoid treating an isolated workout or a half-day of wear as a full day.
            guard buckets[..<12].contains(where: { $0 > 0 }), buckets[12...].contains(where: { $0 > 0 })
            else { continue }
            var curve = buckets
            for hour in (0..<24).reversed() { curve[hour] += curve[hour + 1] }
            if curve[0] < DailyEnergyValidation.kcalMax {
                curves[DateOnly.formatLocalISO(day, calendar: calendar)] = curve
            }
        }
        return curves
    }

    init?(profileOn: String, curves: [[Double]]) {
        guard (Self.minimumDays...Self.historyDays).contains(curves.count),
              curves.allSatisfy(Self.validCurve) else { return nil }
        self.profileOn = profileOn
        dayCount = curves.count
        // Median of each day's *remaining total*, not a sum of hourly medians:
        // a walk at a different hour each day should still count.
        remainingKcal = (0...24).map { hour in energyMedian(curves.map { $0[hour] }) }
    }

    static func validCurve(_ curve: [Double]) -> Bool {
        curve.count == 25 && curve[0] > 0 && curve[24] == 0 &&
            curve.allSatisfy { $0.isFinite && $0 >= 0 && $0 < DailyEnergyValidation.kcalMax } &&
            zip(curve, curve.dropFirst()).allSatisfy { $0 >= $1 }
    }

    /// Use the same cutoff as the recorded activity. Advancing the clock without a
    /// new reading must not silently discard the activity since the last sync.
    static func localSecond(at date: Date?, on today: String, calendar: Calendar) -> Int? {
        guard let date, DateOnly.formatLocalISO(date, calendar: calendar) == today else { return nil }
        let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
        guard let hour = parts.hour, let minute = parts.minute, let second = parts.second else { return nil }
        return hour * 3600 + minute * 60 + second
    }

    func remaining(on today: String, at second: Int?, calendar: Calendar = .current) -> Double {
        guard let second, (0..<86400).contains(second),
              (Self.minimumDays...Self.historyDays).contains(dayCount),
              (0...6).contains(where: { IntakeGrouping.addLocalDateDays(today, days: -$0, calendar: calendar) == profileOn }),
              Self.validCurve(remainingKcal)
        else { return 0 }
        let hour = second / 3600
        let fraction = Double(second % 3600) / 3600
        return remainingKcal[hour] + fraction * (remainingKcal[hour + 1] - remainingKcal[hour])
    }
}

/// The optional forecast input must not make an otherwise valid balance unreadable.
struct EnergyActivityProfileSelection: Decodable, Sendable {
    let first: EnergyActivityProfile?

    init(from decoder: Decoder) throws {
        first = (try? [EnergyActivityProfile](from: decoder))?.first
    }

    static let fields = "energyActivityProfiles(limit: 1) { profileOn dayCount remainingKcal }"
}

/// Callers have already filtered invalid values and required a nonempty history.
func energyMedian(_ values: [Double]) -> Double {
    let sorted = values.sorted()
    return (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
}
