import Foundation

/// One private, backup-excluded file in the Watch app's container. Only the
/// aggregate EnergyActivityProfile belongs in GraphQL or the widget snapshot.
/// The runtime serializes owner changes and merges on the main actor.
public struct WatchActivityHistoryStore {
    private struct History: Codable {
        let ownerID: String
        var curves: [String: [Double]]
    }

    private let file: URL

    public init() {
        self.init(directory: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WatchActivityHistory", isDirectory: true))
    }

    init(directory: URL) {
        file = directory.appendingPathComponent("history-v1.json")
    }

    /// A rolling retention boundary can fall partway through a local date.
    /// Never count that date or let it replace an earlier complete observation.
    public static func firstReadableDay(now: Date, earliest: Date, calendar: Calendar) -> Date {
        let end = calendar.startOfDay(for: now)
        guard earliest < end,
              let start = calendar.date(byAdding: .day, value: -EnergyActivityProfile.historyDays, to: end)
        else { return end }
        if earliest <= start { return start }
        if calendar.startOfDay(for: earliest) == earliest { return earliest }
        return calendar.dateInterval(of: .day, for: earliest)?.end ?? end
    }

    /// Save qualifying dates even below the upload minimum. Re-read complete
    /// dates replace (never add to) their old totals. Keep dates no longer
    /// returned by HealthKit until they leave the local calendar window.
    public func update(ownerID: String, hours: [EnergyActivityProfile.Hour], earliest: Date,
                       now: Date, calendar: Calendar) throws -> EnergyActivityProfile? {
        try Task.checkCancellation()
        let end = calendar.startOfDay(for: now)
        let start = Self.firstReadableDay(now: now, earliest: earliest, calendar: calendar)
        let fresh = EnergyActivityProfile.dailyCurves(hours: hours, start: start, end: end, calendar: calendar)
        let dates = Set((1...EnergyActivityProfile.historyDays).compactMap { offset in
            calendar.date(byAdding: .day, value: -offset, to: end).map {
                DateOnly.formatLocalISO($0, calendar: calendar)
            }
        })
        let prior = try load()
        var history = History(ownerID: ownerID, curves: [:])
        if let prior, prior.ownerID == ownerID {
            history.curves = prior.curves.filter { dates.contains($0.key) && EnergyActivityProfile.validCurve($0.value) }
        }
        history.curves.merge(fresh) { _, latest in latest }
        try save(history)
        // No visible samples can also mean Health read access was revoked.
        guard !hours.isEmpty else { return nil }
        return EnergyActivityProfile(profileOn: DateOnly.formatLocalISO(end, calendar: calendar),
                                     curves: Array(history.curves.values))
    }

    /// A new day has no snapshot yet. Use the history's own owner, not the
    /// presence of today's complication snapshot, during cold account restore.
    public func accountChanged(_ state: WatchAccountState, ownerID: String?) throws {
        switch state {
        case .awaitingLocalContext, .loading:
            guard ownerID != nil else { return }
        case .name:
            break
        default:
            try clear()
            return
        }
        if let history = try load(), history.ownerID != ownerID { try clear() }
    }

    public func clear() throws {
        do { try FileManager.default.removeItem(at: file) }
        catch CocoaError.fileNoSuchFile { return }
    }

    private func load() throws -> History? {
        do { return try JSONDecoder().decode(History.self, from: Data(contentsOf: file)) }
        catch CocoaError.fileReadNoSuchFile { return nil }
        catch is DecodingError {
            try clear()
            return nil
        }
    }

    private func save(_ history: History) throws {
        var directory = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        try JSONEncoder().encode(history).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
