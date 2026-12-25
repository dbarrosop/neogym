import Foundation
import XCTest
@testable import NeoGymKit

@MainActor
final class WatchActivityProfileRefreshTests: XCTestCase {
    private let owner = "owner"

    func testURLSessionWakeWaitsForProfileButDoesNotBlockActuals() async {
        let refresh = WatchActivityProfileRefresh()
        let followUps = WatchBackgroundUploadFollowUps()
        let started = expectation(description: "profile read started")
        var resume: CheckedContinuation<Void, Never>?
        var order: [String] = []
        let completion = WatchCompletionGate { order.append("wake completed") }
        followUps.submit {
            refresh.startIfDue(ownerID: self.owner, now: Date()) {
                await withCheckedContinuation { continuation in
                    resume = continuation
                    started.fulfill()
                }
                order.append("profile uploaded")
            }
            order.append("actuals saved and widget flushed")
            await refresh.waitForBackgroundCompletion(ownerID: self.owner)
            order.append("follow-up finished")
        }
        await fulfillment(of: [started], timeout: 5)
        let finish = Task { await followUps.finishEvents(completion: completion) }
        await Task.yield()
        XCTAssertEqual(order, ["actuals saved and widget flushed"])
        resume?.resume()
        await finish.value
        XCTAssertEqual(order, ["actuals saved and widget flushed", "profile uploaded",
                               "follow-up finished", "wake completed"])
    }

    func testExpiryCancelsOnlyTheJoinedAttemptAndAllowsImmediateRetry() async {
        let refresh = WatchActivityProfileRefresh()
        let now = Date()
        let started = expectation(description: "old attempt running")
        var resume: CheckedContinuation<Void, Never>?
        var cancelled = false
        var retries = 0
        refresh.startIfDue(ownerID: owner, now: now) {
            await withCheckedContinuation { continuation in
                resume = continuation
                started.fulfill()
            }
            cancelled = Task.isCancelled
        }
        await fulfillment(of: [started], timeout: 5)
        let waiting = expectation(description: "wake joined attempt")
        let wake = Task {
            waiting.fulfill()
            await refresh.waitForBackgroundCompletion(ownerID: owner)
        }
        await fulfillment(of: [waiting], timeout: 5)
        wake.cancel()
        // Retry before old work returns. A late cancellation must not clear
        // the throttle or cancel the newer work.
        refresh.startIfDue(ownerID: owner, now: now) { retries += 1 }
        resume?.resume()
        await wake.value
        XCTAssertTrue(cancelled)
        await refresh.waitForBackgroundCompletion(ownerID: owner)
        XCTAssertEqual(retries, 1)
        refresh.startIfDue(ownerID: owner, now: now) { retries += 1 }
        await refresh.waitForBackgroundCompletion(ownerID: owner)
        XCTAssertEqual(retries, 1)
    }

    func testCancelledUploadFollowUpReleasesThrottleAndSkipsOtherOwners() async {
        let refresh = WatchActivityProfileRefresh()
        let followUps = WatchBackgroundUploadFollowUps()
        let started = expectation(description: "upload running")
        let cancelled = expectation(description: "upload cancelled")
        let now = Date()
        var retried = false
        followUps.submit {
            refresh.startIfDue(ownerID: self.owner, now: now) {
                started.fulfill()
                do { try await Task.sleep(nanoseconds: 10_000_000_000) }
                catch is CancellationError { cancelled.fulfill() }
                catch { XCTFail("Unexpected error: \(error)") }
            }
            await refresh.waitForBackgroundCompletion(ownerID: self.owner)
        }
        await fulfillment(of: [started], timeout: 5)
        await refresh.waitForBackgroundCompletion(ownerID: "different")
        followUps.cancelPending()
        await fulfillment(of: [cancelled], timeout: 5)
        refresh.startIfDue(ownerID: owner, now: now) { retried = true }
        await refresh.waitForBackgroundCompletion(ownerID: owner)
        XCTAssertTrue(retried)
    }

    func testThrottleExpiresAfterAnHourOrAtNextLocalDateAndResetsOnSignOut() async throws {
        let refresh = WatchActivityProfileRefresh()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let now = try XCTUnwrap(ExerciseDateParser.parseTimestamp("2026-12-25T22:30:00Z"))
        var count = 0
        for offset in [0, 3599, 3600, 5400] {
            refresh.startIfDue(ownerID: owner, now: now.addingTimeInterval(Double(offset)),
                               calendar: calendar) { count += 1 }
            await refresh.waitForBackgroundCompletion(ownerID: owner)
        }
        XCTAssertEqual(count, 3)
        refresh.cancel()
        refresh.startIfDue(ownerID: owner, now: now.addingTimeInterval(5401), calendar: calendar) { count += 1 }
        await refresh.waitForBackgroundCompletion(ownerID: owner)
        XCTAssertEqual(count, 4)
    }
}
