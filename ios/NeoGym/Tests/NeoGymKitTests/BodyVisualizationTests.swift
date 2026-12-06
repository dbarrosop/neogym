import Foundation
import XCTest
@testable import NeoGymKit

final class BodyVisualizationTests: XCTestCase {
    private var calendar: Calendar {
        var result = Calendar(identifier: .gregorian)
        result.timeZone = TimeZone(identifier: "America/New_York")!
        return result
    }

    private func day(_ number: Int) -> String { String(format: "2026-11-%02d", number) }

    private func summary(_ rows: [(String, Double?, Double?)], today: String) throws -> BodyTrendSummary {
        let points = try rows.map { day, weight, fat in
            BodyMeasurementChartPoint(
                id: day, measuredOn: day, date: try XCTUnwrap(DateOnly.parse(day, calendar: calendar)),
                weightKg: weight, bodyFatPct: fat
            )
        }
        return BodyTrendSummary(points: points, today: today, calendar: calendar)
    }

    func testWarmUpUses13LocalDatesAcrossFallDSTWithIndependentSigns() throws {
        let start = day(5)
        let trend = try summary([
            ("2026-10-22", 100, 100), ("2026-10-23", 70, 24), (start, 71.25, 23.5)
        ], today: start)
        let weight = trend.weight.weeklyChange(from: start, through: start, calendar: calendar)
        let fat = trend.bodyFat.weeklyChange(from: start, through: start, calendar: calendar)
        XCTAssertEqual(weight.map(\.day), [start])
        XCTAssertEqual(weight.map(\.value), [1.25])
        XCTAssertEqual(fat.map(\.value), [-0.5])
        XCTAssertEqual(fat.map(\.coverage), ["Recent: 1 reading · Prior: 1 reading"])
    }

    func testPlotCoordinatesRemainOneDayApartAcrossMidnightDST() throws {
        var midnightCalendar = calendar
        midnightCalendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Sao_Paulo"))
        let days = try ["2018-11-03", "2018-11-04", "2018-11-05"].map { iso in
            try XCTUnwrap(DateOnly.parse(iso, calendar: midnightCalendar))
        }
        XCTAssertEqual(days[2].timeIntervalSince(days[1]), 23 * 3_600)
        let positions = try days.map { date in try XCTUnwrap(DateOnly.dayOrdinal(date, calendar: midnightCalendar)) }
        XCTAssertEqual(positions.map { $0 - positions[0] }, [0, 1, 2])
    }

    func testKeepsTrueZeroAndBreaksAtMissingOrSingletonComparisons() throws {
        let sparse = try summary([1, 2, 7, 8, 9, 11, 25, 26, 30].map { (day($0), 70.1, nil) }, today: day(30))
        let points = sparse.weight.weeklyChange(from: day(8), through: day(30), calendar: calendar)
        XCTAssertEqual(points.map(\.day), [8, 9, 11].map(day))
        XCTAssertEqual(points.map(\.value), [0, 0, 0])
        XCTAssertEqual(points.map(\.currentCount), [3, 3, 4])
        XCTAssertEqual(points.map(\.priorCount), [1, 2, 2])
        XCTAssertEqual(points.map(\.segment), [3, 4, 4])
        XCTAssertTrue(sparse.bodyFat.weeklyChange(from: day(8), through: day(30), calendar: calendar).isEmpty)

        let dense = try summary((1...11).map { (day($0), 71, nil) }, today: day(12))
        let continuous = dense.weight.weeklyChange(from: day(8), through: day(12), calendar: calendar)
        XCTAssertEqual(continuous.map(\.segment), [7, 8, 8, 8])
        XCTAssertEqual(continuous.last?.day, day(11))
        XCTAssertEqual(dense.weight.weekChange, 0) // caption uses today's date, independently of a point
    }

    func testReadingsEveryThirdDayKeepOneLineWhenBothWindowsHaveCoverage() throws {
        let rows: [(String, Double?, Double?)] = (0..<14).map { index in
            let date = IntakeGrouping.addLocalDateDays("2026-10-20", days: index * 3, calendar: calendar)
            return (date, 73 - Double(index) * 0.25, nil)
        }
        let trend = try summary(rows, today: day(30))
        let points = trend.weight.weeklyChange(from: day(1), through: day(30), calendar: calendar)
        XCTAssertEqual(points.map(\.day), rows.dropFirst(4).map { $0.0 })
        XCTAssertTrue(points.allSatisfy { $0.currentCount >= 2 && $0.priorCount >= 2 })
        XCTAssertEqual(Set(points.map(\.segment)).count, 1)
    }

    func testOnlySharedAveragesAnchorAxesUsingFullVisibleValueExtents() throws {
        let left = [(day(1), 70.0), (day(3), 71.0), (day(5), 71.001)]
        let right = [(day(3), 24.0), (day(5), 24.0)]
        let aligned = try XCTUnwrap(ChartAxisScale.sharedDateAligned(
            [70, 71, 71.001, 72], [24, 24], firstReadings: left, secondReadings: right, minimumStep: 0.1
        ))
        XCTAssertEqual(aligned.day, day(3))
        func height(_ value: Double, _ scale: ChartAxisScale) -> Double { (value - scale.min) / (scale.max - scale.min) }
        XCTAssertEqual(height(71, aligned.left), height(24, aligned.right), accuracy: 0.000_001)
        XCTAssertNotEqual(height(70, aligned.left), height(24, aligned.right))
        XCTAssertLessThanOrEqual(height(72, aligned.left), 1)
        XCTAssertNil(ChartAxisScale.sharedDateAligned(
            [70], [24], firstReadings: [left[0]], secondReadings: right, minimumStep: 0.1
        ))
        XCTAssertNil(ChartAxisScale.sharedDateAligned(
            [70, 71], [], firstReadings: left, secondReadings: [], minimumStep: 0.1
        ))

        let flat = try XCTUnwrap(ChartAxisScale.sharedDateAligned(
            [70, 70.001], [24, 24], firstReadings: [(day(3), 70.0), (day(5), 70.001)],
            secondReadings: right, minimumStep: 0.1
        ))
        XCTAssertEqual(flat.day, day(3))
        XCTAssertGreaterThanOrEqual(flat.left.step, 0.1)
        let labels = [flat.left.min, flat.left.mid, flat.left.max].map { flat.left.label($0, distinguishesTicks: true) }
        XCTAssertEqual(Set(labels).count, 3)
    }
}
