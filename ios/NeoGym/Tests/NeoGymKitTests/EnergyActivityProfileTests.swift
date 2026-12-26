import Foundation
import XCTest
@testable import NeoGymKit

final class EnergyActivityProfileTests: XCTestCase {
    private typealias Hour = EnergyActivityProfile.Hour
    private let today = "2026-11-02"
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }

    private func date(_ timestamp: String) throws -> Date {
        try XCTUnwrap(ExerciseDateParser.parseTimestamp(timestamp))
    }

    private func profile() throws -> EnergyActivityProfile {
        let now = try date("2026-11-02T18:00:00Z")
        var hours: [Hour] = []
        for offset in 1...7 {
            let day = try XCTUnwrap(calendar.date(byAdding: .day, value: -offset, to: now))
            // Vary the start of the morning walk. The median at each individual
            // morning hour is zero, but the median remaining before breakfast is not.
            let morning = try XCTUnwrap(calendar.date(bySettingHour: 4 + offset, minute: 0, second: 0, of: day))
            let noon = try XCTUnwrap(calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day))
            hours.append(Hour(start: morning, kcal: 200))
            hours.append(Hour(start: noon, kcal: offset == 1 ? 900 : 100))
        }
        XCTAssertNil(EnergyActivityProfile(hours: Array(hours.dropLast()), now: now, calendar: calendar))
        hours.append(Hour(start: now, kcal: 10000))
        hours.append(Hour(start: try date("2026-11-02T12:00:00Z"), kcal: 10000))
        hours.append(Hour(start: try date("2026-10-04T13:00:00Z"), kcal: 400))
        hours.append(Hour(start: try date("2026-10-04T19:00:00Z"), kcal: 400))
        hours.append(Hour(start: try date("2026-10-05T13:00:00Z"), kcal: 300))
        hours.append(Hour(start: try date("2026-10-05T19:00:00Z"), kcal: .nan))
        return try XCTUnwrap(EnergyActivityProfile(hours: hours, now: now, calendar: calendar))
    }

    func testCurveUsesPreviousDatesAndInterpolatesLocalClock() throws {
        let curve = try profile()
        XCTAssertEqual(curve.profileOn, today)
        XCTAssertEqual(curve.dayCount, 7)
        XCTAssertEqual(curve.remainingKcal.count, 25)
        XCTAssertEqual(curve.remainingKcal.first, 300)
        XCTAssertEqual(curve.remainingKcal.last, 0)
        XCTAssertEqual(curve.remaining(on: today, at: 12 * 3600, calendar: calendar), 100)
        XCTAssertEqual(curve.remaining(on: today, at: 12 * 3600 + 1800, calendar: calendar), 50)
        XCTAssertEqual(curve.remaining(on: today, at: 86399, calendar: calendar), 0)
        XCTAssertEqual(curve.remaining(on: "2026-11-08", at: 0, calendar: calendar), 300)
        XCTAssertEqual(curve.remaining(on: "2026-11-09", at: 0, calendar: calendar), 0)
        XCTAssertEqual(curve.remaining(on: "2026-11-01", at: 0, calendar: calendar), 0)
    }

    func testProjectionAddsOnlyRemainingActivityAndOnlyForTimedImports() throws {
        let curve = try profile()
        func estimate(_ notes: String?, _ updatedAt: String?) -> Double? {
            let current = DailyEnergy(id: today, energyOn: today, activeKcal: 600, restingKcal: 900,
                                      notes: notes, updatedAt: updatedAt)
            return DailyEnergyProjection(
                date: today, today: today, caloriesIn: 1000, dailyEnergy: current,
                history: [DailyEnergy(id: "prior", energyOn: "2026-10-05", restingKcal: 1800)],
                activityProfile: curve, calendar: calendar
            )?.estimatedBurnedKcal
        }
        let importNote = HealthImportMarker.note
        XCTAssertEqual(estimate(importNote, "2026-11-02T17:30:00.234Z"), 2450)
        XCTAssertEqual(estimate(importNote, "2026-11-02T17:30:00-05:00"), 2400)
        XCTAssertEqual(estimate("Manual", "2026-11-02T17:30:00Z"), 2400)
        XCTAssertEqual(estimate(importNote, "2026-11-02T01:00:00Z"), 2400) // previous local date
        XCTAssertEqual(estimate(importNote, nil), 2400)
        XCTAssertEqual(estimate(importNote, "invalid"), 2400)
    }
}
