import Foundation

/// Exponential-backoff retry policy. `sleep` is injectable so tests run instantly.
public struct RetryPolicy: Sendable {
    public var maxAttempts: Int
    public var baseDelay: TimeInterval
    public var factor: Double
    public var maxDelay: TimeInterval
    public var sleep: @Sendable (TimeInterval) async throws -> Void

    public init(
        maxAttempts: Int = 5,
        baseDelay: TimeInterval = 2,
        factor: Double = 2,
        maxDelay: TimeInterval = 30,
        sleep: @escaping @Sendable (TimeInterval) async throws -> Void = { seconds in
            try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        }
    ) {
        self.maxAttempts = maxAttempts
        self.baseDelay = baseDelay
        self.factor = factor
        self.maxDelay = maxDelay
        self.sleep = sleep
    }

    public func delay(afterAttempt attempt: Int) -> TimeInterval {
        min(maxDelay, baseDelay * pow(factor, Double(attempt - 1)))
    }
}

/// Runs `operation` up to `policy.maxAttempts` times with backoff. Cancellation is never retried.
public func withRetry<T>(
    policy: RetryPolicy,
    onRetry: @Sendable (_ failedAttempt: Int, _ error: Error, _ delay: TimeInterval) -> Void = { _, _, _ in },
    operation: @Sendable (_ attempt: Int) async throws -> T
) async throws -> T {
    var attempt = 1
    while true {
        try Task.checkCancellation()
        do {
            return try await operation(attempt)
        } catch {
            if error is CancellationError || Task.isCancelled { throw CancellationError() }
            if attempt >= policy.maxAttempts { throw error }
            let delay = policy.delay(afterAttempt: attempt)
            onRetry(attempt, error, delay)
            try await policy.sleep(delay)
            attempt += 1
        }
    }
}

public struct StalledError: LocalizedError {
    public let seconds: TimeInterval
    public var errorDescription: String? { "Download stalled: no data received for \(Int(seconds)) s." }
}

/// Tracks the last time progress was observed; used to detect a hung connection.
public final class Heartbeat: @unchecked Sendable {
    private let lock = NSLock()
    private var last = Date()
    public init() {}
    public func touch() { lock.lock(); last = Date(); lock.unlock() }
    public var idle: TimeInterval { lock.lock(); defer { lock.unlock() }; return Date().timeIntervalSince(last) }
}

/// Runs `operation`; throws `StalledError` (and cancels the operation) if `heartbeat` goes quiet for `timeout`.
public func withStallWatchdog<T: Sendable>(
    timeout: TimeInterval,
    heartbeat: Heartbeat,
    checkEvery: TimeInterval = 2,
    operation: @escaping @Sendable () async throws -> T
) async throws -> T {
    heartbeat.touch()
    return try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { try await operation() }
        group.addTask {
            while true {
                try await Task.sleep(nanoseconds: UInt64(checkEvery * 1_000_000_000))
                if heartbeat.idle > timeout { throw StalledError(seconds: timeout) }
            }
        }
        defer { group.cancelAll() }
        guard let first = try await group.next() else { throw CancellationError() }
        return first
    }
}
