import Foundation

/// A read-only baseline, never an imported or persisted daily_energy value.
/// Missing, zero and invalid resting totals do not count as observed days.
public struct DailyRestingEnergyBaseline: Codable, Equatable, Sendable {
    public let kcal: Double
    public let dayCount: Int

    public init?(today: String, history: [DailyEnergy], calendar: Calendar = .current) {
        let dates = Set((1...EnergyActivityProfile.historyDays).map {
            IntakeGrouping.addLocalDateDays(today, days: -$0, calendar: calendar)
        })
        var seen = Set<String>()
        let values = history.compactMap { entry -> Double? in
            guard dates.contains(entry.energyOn), let value = entry.restingKcal,
                  value.isFinite, value > 0, value < DailyEnergyValidation.kcalMax,
                  seen.insert(entry.energyOn).inserted else { return nil }
            return value
        }
        guard !values.isEmpty else { return nil }
        kcal = energyMedian(values)
        dayCount = values.count
    }
}

/// Calculate once against the reading, not the display clock. A later sync can
/// carry an unchanged sum; it does not extend the period HealthKit measured.
struct EnergyProjectionTiming {
    let activitySecondOfDay: Int?
    let restingFractionRemaining: Double?

    init?(entry: DailyEnergy, calendar: Calendar) {
        guard entry.notes == HealthImportMarker.note else { return nil }
        self.init(day: entry.energyOn, activeThrough: entry.activeKcal == nil ? nil : entry.activeThrough,
                  restingThrough: entry.restingThrough,
                  readAt: entry.updatedAt.flatMap(ExerciseDateParser.parseTimestamp), calendar: calendar)
    }

    init(day: String, activeThrough: Date?, restingThrough: Date?, readAt: Date?, calendar: Calendar) {
        func sampleEnd(_ date: Date?) -> Date? {
            guard let date, date <= (readAt ?? .distantFuture),
                  DateOnly.formatLocalISO(date, calendar: calendar) == day else { return nil }
            return date
        }

        // Preserve the write/read-time approximation for activity on older imports.
        activitySecondOfDay = EnergyActivityProfile.localSecond(
            at: sampleEnd(activeThrough) ?? readAt, on: day, calendar: calendar
        )
        // Rest accrues over elapsed time, not the wall-clock hour used by the activity curve.
        if let end = sampleEnd(restingThrough),
           let interval = calendar.dateInterval(of: .day, for: end), end > interval.start {
            restingFractionRemaining = interval.end.timeIntervalSince(end) / interval.duration
        } else {
            restingFractionRemaining = nil
        }
    }
}

/// For imports with coverage, predict only the unmeasured part of each metric.
/// Never predicts food.
public struct DailyEnergyProjection: Equatable, Sendable {
    public let estimatedBurnedKcal: Double
    public let estimatedNetKcal: Double
    public let baseline: DailyRestingEnergyBaseline
    public let remainingActiveKcal: Double

    public init?(
        date: String, today: String, caloriesIn: Double, dailyEnergy: DailyEnergy?,
        history: [DailyEnergy], activityProfile: EnergyActivityProfile? = nil, calendar: Calendar = .current
    ) {
        guard date == today, let dailyEnergy, dailyEnergy.energyOn == today,
              let baseline = DailyRestingEnergyBaseline(today: today, history: history, calendar: calendar)
        else { return nil }
        let timing = EnergyProjectionTiming(entry: dailyEnergy, calendar: calendar)
        let remaining = activityProfile?.remaining(on: today, at: timing?.activitySecondOfDay, calendar: calendar)
        self.init(caloriesIn: caloriesIn, activeKcal: dailyEnergy.activeKcal,
                  restingKcal: dailyEnergy.restingKcal, baseline: baseline, remainingActiveKcal: remaining ?? 0,
                  restingFractionRemaining: timing?.restingFractionRemaining)
    }

    public init?(
        caloriesIn: Double, activeKcal: Double?, restingKcal: Double?,
        baseline: DailyRestingEnergyBaseline, remainingActiveKcal: Double = 0,
        restingFractionRemaining: Double? = nil
    ) {
        let active = activeKcal ?? 0
        let resting = restingKcal ?? 0
        guard caloriesIn.isFinite, caloriesIn >= 0,
              active.isFinite, active >= 0, active < DailyEnergyValidation.kcalMax,
              resting.isFinite, resting >= 0, resting < DailyEnergyValidation.kcalMax,
              baseline.kcal.isFinite, baseline.kcal > 0, baseline.kcal < DailyEnergyValidation.kcalMax,
              (1...EnergyActivityProfile.historyDays).contains(baseline.dayCount),
              remainingActiveKcal.isFinite, remainingActiveKcal >= 0,
              remainingActiveKcal < DailyEnergyValidation.kcalMax else { return nil }
        self.baseline = baseline
        self.remainingActiveKcal = remainingActiveKcal
        let projectedResting: Double
        if resting > 0, let fraction = restingFractionRemaining, (0...1).contains(fraction) {
            projectedResting = resting + baseline.kcal * fraction
        } else {
            // Manual totals may already cover the entire day. A write time alone
            // cannot tell us how much rest is included in an imported total.
            projectedResting = max(resting, baseline.kcal)
        }
        estimatedBurnedKcal = active + projectedResting + remainingActiveKcal
        estimatedNetKcal = caloriesIn - estimatedBurnedKcal
    }

    /// "≈2,312 kcal", or "≈2,312" with `includesUnit: false` where a heading
    /// already carries the unit.
    public func burnedValue(locale: Locale = .current, includesUnit: Bool = true) -> String {
        "≈" + Self.kcal(estimatedBurnedKcal, locale: locale, includesUnit: includesUnit)
    }

    /// "≈−851 kcal", or "≈−851" with `includesUnit: false`.
    public func netValue(locale: Locale = .current, includesUnit: Bool = true) -> String {
        let rounded = estimatedNetKcal.rounded()
        let sign = rounded < 0 ? "−" : rounded > 0 ? "+" : ""
        return "≈\(sign)" + Self.kcal(abs(rounded), locale: locale, includesUnit: includesUnit)
    }

    /// Whole kilocalories: an estimate never needs a decimal ("≈2,092", not
    /// "≈2,092.1").
    private static func kcal(_ value: Double, locale: Locale, includesUnit: Bool) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        formatter.roundingMode = .halfUp
        let formatted = formatter.string(from: NSNumber(value: value)) ?? String(Int(value.rounded()))
        return includesUnit ? "\(formatted) kcal" : formatted
    }
}

public extension NutritionOverviewPayload {
    func energyProjection(today: String, calendar: Calendar = .current) -> DailyEnergyProjection? {
        DailyEnergyProjection(
            date: today, today: today, caloriesIn: balance(for: today).caloriesIn,
            dailyEnergy: energyByDate[today], history: dailyEnergyEntries,
            activityProfile: activityProfile, calendar: calendar
        )
    }
}

public extension DailyIntakePayload {
    func energyProjection(date: String, today: String = DateOnly.todayLocalISO(),
                          calendar: Calendar = AppClock.calendar) -> DailyEnergyProjection? {
        DailyEnergyProjection(date: date, today: today, caloriesIn: loggedTotals.kcal,
                              dailyEnergy: dailyEnergy, history: energyHistory,
                              activityProfile: activityProfile, calendar: calendar)
    }
}
