import Foundation
import XCTest
@testable import NeoGymKit

final class WatchActivityHistoryTests: XCTestCase {
    private typealias Hour = EnergyActivityProfile.Hour
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }

    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var store: WatchActivityHistoryStore { WatchActivityHistoryStore(directory: directory) }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }

    private func date(_ iso: String) throws -> Date {
        try XCTUnwrap(ExerciseDateParser.parseTimestamp(iso))
    }

    private func shift(_ day: Date, _ offset: Int) throws -> Date {
        try XCTUnwrap(calendar.date(byAdding: .day, value: offset, to: day))
    }

    private func hours(before now: Date, count: Int, morning: Double = 100) throws -> [Hour] {
        try (1...count).flatMap { offset in
            let day = try shift(now, -offset)
            let am = try XCTUnwrap(calendar.date(bySettingHour: 10, minute: 0, second: 0, of: day))
            let pm = try XCTUnwrap(calendar.date(bySettingHour: 17, minute: 0, second: 0, of: day))
            return [Hour(start: am, kcal: morning), Hour(start: pm, kcal: 50)]
        }
    }

    private func merge(_ hours: [Hour], now: Date, earliest: Date = .distantPast,
                       user: String = "alice") throws -> EnergyActivityProfile? {
        // Each update reopens the file, as on a fresh watch process launch.
        try store.update(ownerID: user, hours: hours, earliest: earliest, now: now, calendar: calendar)
    }

    func testRollingWeekGrowsThroughRelaunchAndPrunesTo28LocalDates() throws {
        for clock in ["09:00", "18:00"] {
            try store.clear()
            let start = try date("2026-10-25T\(clock):00-04:00")
            for offset in 0...29 {
                let now = try shift(start, offset)
                let cutoff = try shift(now, -7)
                let profile = try merge(hours(before: now, count: 7), now: now, earliest: cutoff)
                if offset == 0 {
                    XCTAssertNil(profile, "Only six complete dates regardless of time of day")
                } else {
                    XCTAssertEqual(profile?.dayCount, min(6 + offset, 28))
                    XCTAssertEqual(profile?.remainingKcal.first, 150)
                }
            }
            let later = try shift(start, 60)
            XCTAssertNil(try merge(hours(before: later, count: 6), now: later))
        }
    }

    func testBoundaryCannotOverwriteFullDayButCompleteCorrectionsReplaceOldTotals() throws {
        let now = try date("2026-12-25T09:00:00-05:00")
        let midnight = calendar.startOfDay(for: try shift(now, -7))
        let input = try hours(before: now, count: 7).enumerated().map { index, hour in
            Hour(start: hour.start, kcal: index.isMultiple(of: 2) ? Double(7 - index / 2) : 50)
        }
        let profile = try XCTUnwrap(merge(input, now: now, earliest: midnight))
        XCTAssertEqual(profile.remainingKcal.first, 54)
        var corrected = input
        corrected[12] = Hour(start: corrected[12].start, kcal: 100)
        XCTAssertEqual(try merge(corrected, now: now, earliest: midnight.addingTimeInterval(1)), profile)
        XCTAssertEqual(try merge(corrected, now: now, earliest: midnight)?.remainingKcal.first, 55)
        XCTAssertEqual(try merge(corrected, now: now)?.dayCount, 7)
        XCTAssertNil(try merge([], now: now), "Do not republish from disk alone after an empty Health read")
    }

    func testHalfDaysDoNotQualifyAndBothDSTHoursAreAccumulated() throws {
        let now = try date("2026-11-02T18:00:00-05:00")
        let previous = try hours(before: shift(now, -1), count: 6)
        var input = previous + [
            Hour(start: try date("2026-11-01T01:00:00-04:00"), kcal: 40),
            Hour(start: try date("2026-11-01T01:00:00-05:00"), kcal: 60)
        ]
        XCTAssertNil(try merge(input, now: now))
        input.append(Hour(start: try date("2026-11-01T16:00:00-05:00"), kcal: 50))
        let profile = try XCTUnwrap(merge(input, now: now))
        XCTAssertEqual(profile.dayCount, 7)
        // Give three other dates lower totals so this particular day is the median.
        let lower = try hours(before: shift(now, -1), count: 3, morning: 20)
        XCTAssertEqual(try merge(lower, now: now)?.remainingKcal.first, 150)
        for boundary in ["2026-03-08T01:00:00-05:00", "2026-11-01T01:00:00-04:00"] {
            let first = WatchActivityHistoryStore.firstReadableDay(
                now: try date(boundary).addingTimeInterval(2 * 86400), earliest: try date(boundary), calendar: calendar
            )
            XCTAssertEqual(first, try shift(calendar.startOfDay(for: date(boundary)), 1))
        }
    }

    func testOwnerAndBlockingStatesCannotRestorePreviousDays() throws {
        let now = try date("2026-12-25T15:00:00Z")
        let full = try hours(before: now, count: 7)
        let short = Array(full.prefix(2))
        XCTAssertNotNil(try merge(full, now: now))
        try store.accountChanged(.awaitingLocalContext, ownerID: nil)
        try store.accountChanged(.loading, ownerID: "alice")
        try store.accountChanged(.name("Alice"), ownerID: "alice")
        XCTAssertNotNil(try merge(short, now: now))
        XCTAssertNil(try merge(short, now: now, user: "bob"))
        XCTAssertNil(try merge(short, now: now))
        for state in [WatchAccountState.signedOut, .clearing, .phoneSignedOut, .reauthenticate, .authError] {
            XCTAssertNotNil(try merge(full, now: now))
            try store.accountChanged(state, ownerID: "alice")
            XCTAssertNil(try merge(short, now: now))
        }
        XCTAssertNotNil(try merge(full, now: now))
        try store.accountChanged(.name("Bob"), ownerID: "bob")
        XCTAssertNil(try merge(short, now: now))
    }

    func testInsufficientHistoryIsDistinguishableFromAReadOrUploadError() {
        let event = WatchEvent(action: .activityProfile, outcome: .skipped, skipReason: .insufficientHistory)
        XCTAssertEqual(event.action.title, "Activity profile")
        XCTAssertEqual(event.diagnosticDetails, "insufficient activity history")
        for stage in [WatchEventStage.healthRead, .activityHistory, .backendWrite] {
            let error = WatchEvent(action: .activityProfile, outcome: .failed, stage: stage)
            XCTAssertEqual(error.failureDetails, stage.title)
        }
    }
}
