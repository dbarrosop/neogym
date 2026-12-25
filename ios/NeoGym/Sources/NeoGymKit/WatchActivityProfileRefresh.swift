import Foundation

/// Foreground callers launch optional work without waiting for it. Background
/// callers additionally hold their wake after actuals and widget work finish.
@MainActor
public final class WatchActivityProfileRefresh {
    private struct Attempt {
        let ownerID: String
        let startedAt: Date
        let task: Task<Void, Never>
    }

    private var attempt: Attempt?

    public init() {}

    public func startIfDue(ownerID: String, now: Date, calendar: Calendar = .current,
                           work: @escaping @MainActor () async -> Void) {
        // Keep the hourly throttle for normal failures and insufficient data.
        // An expired wake cancels the exact task it joined, immediately making
        // a retry eligible even if that task has not unwound yet.
        if let attempt, attempt.ownerID == ownerID, !attempt.task.isCancelled,
           calendar.isDate(now, inSameDayAs: attempt.startedAt),
           now.timeIntervalSince(attempt.startedAt) < 3600 { return }
        cancel()
        attempt = Attempt(ownerID: ownerID, startedAt: now, task: Task {
            guard !Task.isCancelled else { return }
            await work()
        })
    }

    public func waitForBackgroundCompletion(ownerID: String) async {
        guard let attempt, attempt.ownerID == ownerID else { return }
        let task = attempt.task
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    public func cancel() {
        attempt?.task.cancel()
        attempt = nil
    }
}
