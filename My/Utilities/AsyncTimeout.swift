import Foundation

/// Runs `operation`, returning its result, or `nil` if it does not finish
/// within `timeout` (or throws).
///
/// The losing child task is cancelled. A non-cancellation-aware operation
/// (e.g. a Firebase SDK read) keeps running detached, but its result is
/// ignored — the point is to never let a stalled call pin the caller.
func withTimeoutOrNil<T: Sendable>(
    _ timeout: Duration,
    operation: @escaping @Sendable () async throws -> T
) async -> T? {
    await withTaskGroup(of: T?.self) { group in
        group.addTask { try? await operation() }
        group.addTask {
            try? await Task.sleep(for: timeout)
            return nil
        }
        let result = await group.next() ?? nil
        group.cancelAll()
        return result
    }
}
