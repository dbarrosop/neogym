import Foundation
import HealthKit
import NeoGymKit

/// Read-only watch HealthKit access. Authorization is requested only from an explicit Energy-page tap;
/// observer callbacks and scheduled background refreshes never present a permission prompt.
final class WatchHealthEnergy: WatchEnergyHealthStageReporting, @unchecked Sendable {
    private let store = HKHealthStore()
    private let calendar = Calendar.current
    private var observers: [HKObserverQuery] = []
    private var registration: WatchObserverRegistrationGate?
    private let active = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned)!
    private let resting = HKQuantityType.quantityType(forIdentifier: .basalEnergyBurned)!

    func authorize() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { throw WatchHealthError.unavailable }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            store.requestAuthorization(toShare: [], read: [active, resting]) { success, error in
                if let error { continuation.resume(throwing: error) }
                else if success { continuation.resume() }
                else { continuation.resume(throwing: WatchHealthError.authorizationFailed) }
            }
        }
    }

    func startObserving(
        onChange: @escaping @Sendable (WatchEventMetric, UUID) -> Void,
        onCompletion: @escaping @Sendable (WatchEventMetric, UUID, WatchEventOutcome, Int, Date) -> Void,
        onFailure: @escaping @Sendable (WatchEventMetric, WatchEventAction, WatchEventStage,
                                       Int?, WatchEventErrorSource) -> Void
    ) {
        guard observers.isEmpty, HKHealthStore.isHealthDataAvailable() else { return }
        let gate = WatchObserverRegistrationGate()
        registration = gate
        for (type, metric) in [(active, WatchEventMetric.activeEnergy), (resting, .restingEnergy)] {
            let query = HKObserverQuery(sampleType: type, predicate: nil) { _, completion, error in
                if let error {
                    let (code, source) = Self.failureDetails(error, stage: .observerQuery)
                    onFailure(metric, .healthObservation, .observerQuery, code, source)
                    completion()
                    return
                }
                let id = UUID()
                let receivedAt = Date()
                // The synchronous handoff persists a pending marker before
                // HealthKit is acknowledged. Never hold its callback through
                // account validation, HealthKit queries or network work: a
                // suspended watch cannot run an in-process watchdog.
                let accepted = gate.runIfActive { onChange(metric, id) }
                let finished = WatchObserverCompletionGate(completion)
                if finished.complete(), accepted {
                    let acknowledgedAt = Date()
                    onCompletion(metric, id, .acknowledged,
                                 max(0, Int(acknowledgedAt.timeIntervalSince(receivedAt).rounded(.up))),
                                 acknowledgedAt)
                }
            }
            observers.append(query)
            store.execute(query)
            store.enableBackgroundDelivery(for: type, frequency: .hourly) { success, error in
                guard !success || error != nil else { return }
                let (code, source) = Self.failureDetails(error, stage: .backgroundDelivery)
                onFailure(metric, .healthBackgroundDelivery, .backgroundDelivery, code, source)
            }
        }
    }

    func stopObserving() {
        registration?.invalidate()
        registration = nil
        for query in observers { store.stop(query) }
        observers.removeAll()
    }

    private static func failureDetails(_ error: (any Error)?, stage: WatchEventStage) -> (Int?, WatchEventErrorSource) {
        guard let error else { return (nil, .other) }
        let classification = WatchEventFailureClassification(error: error, stage: stage)
        return (classification.code, classification.source)
    }

    /// A separate, best-effort historical read. The seven-day actuals import and
    /// HealthKit observer acknowledgement never wait on the forecast.
    func activityHistory(now: Date, calendar: Calendar) async throws
        -> (earliest: Date, hours: [EnergyActivityProfile.Hour]) {
        guard HKHealthStore.isHealthDataAvailable() else { throw WatchHealthError.unavailable }
        let end = calendar.startOfDay(for: now)
        let earliest = store.earliestPermittedSampleDate()
        let start = WatchActivityHistoryStore.firstReadableDay(now: now, earliest: earliest, calendar: calendar)
        guard start < end else { return (earliest, []) }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end,
                                                    options: [.strictStartDate, .strictEndDate])
        let query = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: active, predicate: predicate), options: .cumulativeSum,
            anchorDate: start, intervalComponents: DateComponents(hour: 1)
        )
        let collection = try await query.result(for: store)
        try Task.checkCancellation()
        var hours: [EnergyActivityProfile.Hour] = []
        collection.enumerateStatistics(from: start, to: end) { statistics, _ in
            guard let quantity = statistics.sumQuantity() else { return }
            hours.append(.init(start: statistics.startDate, kcal: quantity.doubleValue(for: .kilocalorie())))
        }
        // A rolling cutoff can move past midnight while the query is running.
        return (max(earliest, store.earliestPermittedSampleDate()), hours)
    }

    func dailyEnergyEntries() async throws -> [HealthDailyEnergy] {
        try await dailyEnergyEntries(report: nil)
    }

    func dailyEnergyEntries(report: WatchEnergyStageReporter?) async throws -> [HealthDailyEnergy] {
        guard HKHealthStore.isHealthDataAvailable() else { return [] }
        let today = calendar.startOfDay(for: Date())
        let start = calendar.date(byAdding: .day, value: -6, to: today)!
        let end = calendar.date(byAdding: .day, value: 1, to: today)!
        async let activeValues = dailyTotals(type: active, start: start, end: end,
                                              stage: .activeHealthQuery, report: report)
        async let restingValues = dailyTotals(type: resting, start: start, end: end,
                                               stage: .restingHealthQuery, report: report)
        let activeSamples: MetricTotals
        do {
            activeSamples = try await activeValues
        } catch {
            if error is CancellationError { throw error }
            throw WatchHealthSyncFailure(stage: .activeHealthQuery, cause: error)
        }
        let restingSamples: MetricTotals
        do {
            restingSamples = try await restingValues
        } catch {
            if error is CancellationError { throw error }
            throw WatchHealthSyncFailure(stage: .restingHealthQuery, cause: error)
        }
        return HealthDailyEnergyGrouper.sum(
            active: activeSamples.days, resting: restingSamples.days,
            activeThrough: activeSamples.through, restingThrough: restingSamples.through,
            calendar: calendar
        )
    }

    private struct MetricTotals: Sendable {
        var days: [(measuredOn: String, value: Double)] = []
        var through: Date?
    }

    private func dailyTotals(type: HKQuantityType, start: Date, end: Date,
                             stage: WatchEventStage, report: WatchEnergyStageReporter?) async throws
        -> MetricTotals {
        let calendar = self.calendar
        let store = self.store
        return try await WatchEnergyStageTrace(report).run(stage) {
            try await withCheckedThrowingContinuation { continuation in
                let predicate = HKQuery.predicateForSamples(withStart: start, end: end,
                                                            options: [.strictStartDate, .strictEndDate])
                let query = HKStatisticsCollectionQuery(quantityType: type, quantitySamplePredicate: predicate,
                                                        options: [.cumulativeSum, .mostRecent], anchorDate: start,
                                                        intervalComponents: DateComponents(day: 1))
                query.initialResultsHandler = { query, collection, error in
                    defer { store.stop(query) }
                    if let error { continuation.resume(throwing: error); return }
                    var values = MetricTotals()
                    let readAt = Date()
                    collection?.enumerateStatistics(from: start, to: end) { statistics, _ in
                        guard let quantity = statistics.sumQuantity() else { return }
                        values.days.append((DateOnly.formatLocalISO(statistics.startDate, calendar: calendar),
                                            quantity.doubleValue(for: .kilocalorie())))
                        // The bucket ends at midnight, not at the last contributing sample.
                        // Pair today's sum with the sample end from this exact statistics result.
                        if statistics.startDate <= readAt, readAt < statistics.endDate,
                           let last = statistics.mostRecentQuantityDateInterval()?.end,
                           last > statistics.startDate, last <= readAt {
                            values.through = Date(timeIntervalSince1970: floor(last.timeIntervalSince1970))
                        }
                    }
                    continuation.resume(returning: values)
                }
                store.execute(query)
            }
        }
    }
}

private enum WatchHealthError: LocalizedError {
    case unavailable, authorizationFailed
    var errorDescription: String? {
        switch self {
        case .unavailable: "Apple Health is unavailable on this watch."
        case .authorizationFailed: "Apple Health permission was not granted."
        }
    }
}
