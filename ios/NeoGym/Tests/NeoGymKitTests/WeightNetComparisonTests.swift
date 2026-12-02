import Foundation
import XCTest
@testable import NeoGymKit

final class WeightNetComparisonTests: XCTestCase {
    private let today = "2026-03-12"

    private func fixture(partialDay: String = "2026-03-12") throws -> WeightNetTrend {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let measurements: [(String, Double)] = [
            ("2026-01-28", 84), ("2026-02-05", 80), ("2026-02-10", 82), ("2026-02-28", 80), ("2026-03-01", 80),
            ("2026-03-02", 80), ("2026-03-06", 80), ("2026-03-07", 80), ("2026-03-08", 80),
            ("2026-03-10", 80), ("2026-03-11", 82), (today, 105)
        ]
        let points = try measurements.map { day, weight in
            BodyMeasurementChartPoint(
                id: day, measuredOn: day, date: try XCTUnwrap(DateOnly.parse(day, calendar: calendar)),
                weightKg: weight, bodyFatPct: nil
            )
        }
        let intake: [(String, Double)] = [
            ("2026-02-04", 100), ("2026-02-05", 100), ("2026-02-10", 400), ("2026-02-11", 200), ("2026-03-05", 2100),
            ("2026-03-07", 1100), ("2026-03-08", 2000), ("2026-03-09", 5000), ("2026-03-11", 1800), (today, 2900)
        ]
        let energy: [(String, Double)] = [
            ("2026-02-04", 50), ("2026-02-05", 200), ("2026-02-10", 200), ("2026-02-11", 200), ("2026-03-05", 2200),
            ("2026-03-07", 1000), ("2026-03-08", 2000), ("2026-03-10", 2000), ("2026-03-11", 2000), (today, 2000)
        ]
        let history = NutritionCalorieHistory(
            days: intake.map { day, kcal in
                NutritionCalorieHistoryDay(logDate: day, nutritionLogEntries: [
                    NutritionCalorieHistoryEntry(grams: .number(100), snapshotKcalPer100g: .number(kcal))
                ])
            },
            dailyEnergyEntries: energy.map { DailyEnergy(id: $0.0, energyOn: $0.0, activeKcal: $0.1) },
            calendar: calendar
        )
        let now = try XCTUnwrap(DateOnly.parse(partialDay, calendar: calendar))
        let range = ChartHistoryRange.recentDays(31, now: now, calendar: calendar)
        let calories = CalorieTrend(
            history: history, today: partialDay, visibleFrom: range.visibleFrom(calendar: calendar), calendar: calendar
        )
        return WeightNetTrend(
            today: today, dayCount: 30, measurements: points, netAverage: calories.netAverage, calendar: calendar
        )
    }

    func testPlotsWeeklyWeightChangeAndNetAverageAcrossDST() throws {
        let trend = try fixture()
        XCTAssertEqual(trend.days, "2026-02-10"..."2026-03-11")
        let first = try XCTUnwrap(trend.weight.first)
        XCTAssertEqual(first.day, "2026-02-10")
        XCTAssertEqual(first.value, -3)
        XCTAssertEqual(first.currentCount, 2)
        XCTAssertEqual(first.priorCount, 1)
        XCTAssertFalse(trend.weight.contains { $0.day == "2026-02-28" })
        XCTAssertEqual(trend.weight.first { $0.day == "2026-03-08" }?.value, 0)
        XCTAssertEqual(try XCTUnwrap(trend.weight.last?.value), 0.4, accuracy: 0.00001)
        XCTAssertEqual(trend.net.first?.day, "2026-02-10")
        XCTAssertEqual(try XCTUnwrap(trend.net.first?.value), 150 / 3, accuracy: 0.00001)
        XCTAssertEqual(try XCTUnwrap(trend.net.first { $0.day == "2026-02-11" }?.value), 100 / 3, accuracy: 0.00001)
        XCTAssertEqual(trend.net.first { $0.day == "2026-03-08" }?.value, 0)
        XCTAssertEqual(trend.net.last?.value, -50)
        XCTAssertFalse(trend.net.contains { $0.day == "2026-03-09" || $0.day == "2026-03-10" })
        XCTAssertFalse(trend.weight.contains { $0.day == today })
        XCTAssertFalse(trend.net.contains { $0.day == today })
    }

    func testSavedNetDoesNotExtendToItsThenPartialDate() throws {
        let trend = try fixture(partialDay: "2026-03-08")
        XCTAssertEqual(trend.net.last?.day, "2026-03-07")
        XCTAssertEqual(trend.weight.last?.day, "2026-03-11")
    }
}
