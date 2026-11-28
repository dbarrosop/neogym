import Foundation
import XCTest
@testable import NeoGymKit

final class WeightNetComparisonTests: XCTestCase {
    private let today = "2026-03-12"

    private func fixture(partialDay: String = "2026-03-12", firstNetDay: String = "2026-02-11") throws -> WeightNetComparison {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let measurements: [(String, Double)] = [
            ("2026-01-28", 80), ("2026-02-10", 82), ("2026-02-28", 80), ("2026-03-01", 80),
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
            ("2026-02-05", 100), ("2026-02-10", 400), ("2026-02-11", 200), ("2026-03-05", 2100),
            ("2026-03-07", 1100), ("2026-03-08", 2000), ("2026-03-09", 5000), ("2026-03-11", 1800), (today, 2900)
        ]
        let energy: [(String, Double)] = [
            ("2026-02-05", 200), ("2026-02-10", 200), ("2026-02-11", 200), ("2026-03-05", 2200),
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
        let lastNetDay = IntakeGrouping.addLocalDateDays(partialDay, days: -1, calendar: calendar)
        return WeightNetComparison(
            today: today, measurements: points,
            calories: CalorieTrend(history: history, today: partialDay, visibleFrom: firstNetDay, calendar: calendar),
            completeNetRange: firstNetDay...lastNetDay, calendar: calendar
        )
    }

    func testOneThirtyDateLocalDomainPreservesZerosWindowCoverageAndGapsIndependently() throws {
        let comparison = try fixture()
        XCTAssertEqual(comparison.days.count, 30)
        XCTAssertEqual(comparison.days.first, "2026-02-10")
        XCTAssertEqual(comparison.days.last, "2026-03-11")
        XCTAssertEqual(Array(comparison.days.suffix(5)), (7...11).map { String(format: "2026-03-%02d", $0) })
        let first = comparison.inspect("2026-02-10")
        XCTAssertEqual(first.weight?.value, 2)
        XCTAssertEqual(first.weight?.currentCount, 1)
        XCTAssertEqual(first.weight?.priorCount, 1)
        XCTAssertNil(first.net)
        XCTAssertTrue(first.netOutsideHistory)
        let next = try XCTUnwrap(comparison.inspect("2026-02-11").net)
        XCTAssertEqual(next.value, 100 / 3, accuracy: 0.00001)
        XCTAssertEqual(next.dates, 3)
        let sunday = comparison.inspect("2026-03-08")
        XCTAssertEqual(sunday.weight?.value, 0)
        XCTAssertEqual(sunday.weight?.currentCount, 4)
        XCTAssertEqual(sunday.weight?.priorCount, 2)
        XCTAssertEqual(sunday.net?.value, 0)
        XCTAssertEqual(sunday.net?.dates, 3)
        let gap = comparison.inspect("2026-03-09")
        XCTAssertNil(gap.weight)
        XCTAssertNil(gap.net)
        XCTAssertFalse(gap.netOutsideHistory)
        let tuesday = comparison.inspect("2026-03-10")
        XCTAssertNotEqual(tuesday.weight?.segment, sunday.weight?.segment)
        XCTAssertNil(tuesday.net)
        let latest = comparison.inspect("2026-03-11")
        XCTAssertEqual(try XCTUnwrap(latest.weight?.value), 0.4, accuracy: 0.00001)
        XCTAssertEqual(latest.weight?.segment, tuesday.weight?.segment)
        XCTAssertEqual(latest.net?.value, -50)
        XCTAssertEqual(latest.net?.dates, 4)
        XCTAssertNotEqual(latest.net?.segment, sunday.net?.segment)
        XCTAssertNil(comparison.inspect(today).weight)
        XCTAssertNil(comparison.inspect(today).net)
    }

    func testOlderLoadedBoundsDoNotUseLatestNetPointAsTheCutoffOrHideWeight() throws {
        let comparison = try fixture(partialDay: "2026-03-10", firstNetDay: "2026-02-09")
        XCTAssertEqual(comparison.netRange, "2026-02-10"..."2026-03-09")
        XCTAssertEqual(comparison.net.last?.day, "2026-03-08")
        XCTAssertFalse(comparison.inspect("2026-03-09").netOutsideHistory)
        let latest = comparison.inspect("2026-03-11")
        XCTAssertTrue(latest.netOutsideHistory)
        XCTAssertNil(latest.net)
        XCTAssertEqual(try XCTUnwrap(latest.weight?.value), 0.4, accuracy: 0.00001)
    }
}
