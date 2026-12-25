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

/// Resting baseline plus activity recorded and, for an imported reading with a
/// recent profile, expected activity after that reading. Never predicts food.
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
        var remaining = 0.0
        // Manual entries may already represent an entire day.
        if dailyEnergy.notes == HealthImportMarker.note, let activityProfile {
            let cutoff = EnergyActivityProfile.localSecond(
                at: dailyEnergy.updatedAt.flatMap(ExerciseDateParser.parseTimestamp), on: today, calendar: calendar
            )
            remaining = activityProfile.remaining(on: today, at: cutoff, calendar: calendar)
        }
        self.init(caloriesIn: caloriesIn, activeKcal: dailyEnergy.activeKcal,
                  restingKcal: dailyEnergy.restingKcal, baseline: baseline, remainingActiveKcal: remaining)
    }

    public init?(
        caloriesIn: Double, activeKcal: Double?, restingKcal: Double?,
        baseline: DailyRestingEnergyBaseline, remainingActiveKcal: Double = 0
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
        estimatedBurnedKcal = active + max(resting, baseline.kcal) + remainingActiveKcal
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
