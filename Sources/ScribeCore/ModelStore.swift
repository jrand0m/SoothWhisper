import Foundation

public enum ModelPhase: Equatable, Sendable {
    case checking
    case needsDownload
    case downloading(step: String, fraction: Double, attempt: Int)
    case waitingToRetry(step: String, attempt: Int, maxAttempts: Int, seconds: Int, message: String)
    case loading(String)
    case ready
    case failed(String)

    public var isBusy: Bool {
        switch self {
        case .checking, .downloading, .waitingToRetry, .loading: return true
        default: return false
        }
    }
}

/// Abstraction over the real model backend so the download/retry state machine can be unit-tested.
public protocol ModelProvisioner: Sendable {
    var whisperVariant: String { get }
    func isInstalled(_ component: ModelComponent) -> Bool
    func download(_ component: ModelComponent, progress: @escaping @Sendable (Double) -> Void) async throws
    func load(_ component: ModelComponent) async throws
    func delete(_ component: ModelComponent) throws
    func setWhisperVariant(_ variant: String)
}

public enum ModelComponent: String, CaseIterable, Sendable {
    case whisper, diarizer
    public var title: String { self == .whisper ? "Whisper model" : "Speaker model" }
}

/// Owns the first-run download / load state for all models. Single-flight: one `prepare` at a time.
@MainActor
public final class ModelStore: ObservableObject {
    @Published public private(set) var phase: ModelPhase = .checking
    @Published public private(set) var log: [String] = []

    public let provisioner: any ModelProvisioner
    public var retryPolicy: RetryPolicy
    public var stallTimeout: TimeInterval
    private var task: Task<Void, Never>?
    private var generation = 0

    public init(provisioner: any ModelProvisioner, retryPolicy: RetryPolicy = RetryPolicy(), stallTimeout: TimeInterval = 90) {
        self.provisioner = provisioner
        self.retryPolicy = retryPolicy
        self.stallTimeout = stallTimeout
    }

    public var isReady: Bool { phase == .ready }

    /// Download whatever is missing, then load. Safe to call repeatedly; no-op while busy.
    public func prepare() {
        guard task == nil else { return }
        start { _ in }
    }

    /// Explicit user retry after a failure.
    public func retry() { prepare() }

    /// Delete every model file and fetch again.
    public func redownload() {
        start { [weak self] store in
            store.append("Re-download requested: deleting local models")
            for c in ModelComponent.allCases { try? store.provisioner.delete(c) }
            _ = self
        }
    }

    public func cancel() { task?.cancel() }

    /// Dismiss a failure without retrying; models stay missing until the user presses Download/Retry.
    public func dismissError() {
        if case .failed = phase { phase = .needsDownload }
    }

    public func switchVariant(_ variant: String) {
        start { store in store.provisioner.setWhisperVariant(variant) }
    }

    /// Cancels any running preparation, waits for it to unwind, runs `setup`, then prepares.
    private func start(setup: @escaping (ModelStore) -> Void) {
        let previous = task
        previous?.cancel()
        generation += 1
        let mine = generation
        task = Task { [weak self] in
            await previous?.value
            guard let self, self.generation == mine else { return }
            setup(self)
            await self.runPrepare(generation: mine)
        }
    }

    /// Clears `task` and publishes the terminal phase in one synchronous step, so an immediate
    /// Retry press after `.failed` is never swallowed by a still-registered task.
    private func finish(_ newPhase: ModelPhase, generation mine: Int) {
        if generation == mine { task = nil }
        phase = newPhase
    }

    // MARK: - State machine

    func runPrepare(generation mine: Int) async {
        phase = .checking
        let p = provisioner
        do {
            // weights: whisper download 80%, diarizer download 8%, loading 12%
            var repairs = 0
            while true {
                for (component, base, span) in [(ModelComponent.whisper, 0.0, 0.80), (.diarizer, 0.80, 0.08)] {
                    if p.isInstalled(component) { continue }
                    try await downloadWithRetry(component, base: base, span: span)
                }
                do {
                    for component in ModelComponent.allCases {
                        phase = .loading("Loading \(component.title.lowercased()) (first launch compiles for the Neural Engine, this can take a few minutes)…")
                        do { try await loadWithRetry(component) } catch where !(error is CancellationError) {
                            // Installed but unloadable = corrupt or truncated files: purge that component.
                            append("\(component.title) failed to load (\(error.localizedDescription)); deleting it to fetch again")
                            try? p.delete(component)
                            throw error
                        }
                    }
                    break
                } catch where !(error is CancellationError) && repairs < 1 {
                    repairs += 1
                }
            }
            append("Models ready")
            finish(.ready, generation: mine)
        } catch is CancellationError {
            finish(.failed("Cancelled. Press Retry to continue."), generation: mine)
        } catch {
            append("Failed: \(error.localizedDescription)")
            finish(.failed(Self.describe(error)), generation: mine)
        }
    }

    private func downloadWithRetry(_ component: ModelComponent, base: Double, span: Double) async throws {
        let p = provisioner
        let policy = retryPolicy
        let stall = stallTimeout
        let title = component.title
        try await withRetry(policy: policy, onRetry: { [weak self] attempt, error, delay in
            Task { @MainActor in
                self?.append("\(title): attempt \(attempt) failed (\(error.localizedDescription)); retrying in \(Int(delay)) s")
                self?.phase = .waitingToRetry(step: title, attempt: attempt, maxAttempts: policy.maxAttempts,
                                              seconds: Int(delay), message: Self.describe(error))
            }
        }) { attempt in
            await MainActor.run { self.phase = .downloading(step: title, fraction: base, attempt: attempt) }
            let beat = Heartbeat()
            try await withStallWatchdog(timeout: stall, heartbeat: beat) {
                try await p.download(component) { fraction in
                    beat.touch()
                    Task { @MainActor [weak self] in
                        self?.phase = .downloading(step: title, fraction: base + span * min(max(fraction, 0), 1), attempt: attempt)
                    }
                }
            }
        }
    }

    private func loadWithRetry(_ component: ModelComponent) async throws {
        let p = provisioner
        var policy = retryPolicy
        policy.maxAttempts = min(policy.maxAttempts, 3)
        try await withRetry(policy: policy, onRetry: { [weak self] attempt, error, _ in
            Task { @MainActor in self?.append("Load \(component.rawValue) attempt \(attempt) failed: \(error.localizedDescription)") }
        }) { _ in try await p.load(component) }
    }

    func append(_ line: String) {
        log.append(line)
        if log.count > 200 { log.removeFirst(log.count - 200) }
    }

    static func describe(_ error: Error) -> String {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain {
            switch ns.code {
            case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost, NSURLErrorTimedOut, NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost:
                return "Network problem: \(error.localizedDescription) Check your connection and press Retry."
            default: break
            }
        }
        return error.localizedDescription
    }
}
