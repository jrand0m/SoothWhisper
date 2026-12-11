import Foundation

public enum JobStatus: Equatable, Sendable {
    case queued
    case extracting(Double)
    case waitingForModels
    case transcribing(Double)
    case diarizing
    case writing
    case done(URL)
    case failed(String)
    case cancelled

    public var isActive: Bool {
        switch self {
        case .extracting, .transcribing, .diarizing, .writing, .waitingForModels: return true
        default: return false
        }
    }
    public var isFinished: Bool {
        switch self { case .done, .failed, .cancelled: return true; default: return false }
    }
}

@MainActor
public final class Job: ObservableObject, Identifiable {
    public let id = UUID()
    public let url: URL
    public let speakers: SpeakerSetting
    public let language: LanguageOption
    @Published public var status: JobStatus = .queued
    @Published public var detail: String = ""
    @Published public var startedAt: Date?
    var task: Task<Void, Never>?

    init(url: URL, speakers: SpeakerSetting, language: LanguageOption) {
        self.url = url; self.speakers = speakers; self.language = language
    }
}

/// Sequential transcription queue (the Neural Engine / GPU are the bottleneck, so one job at a time).
@MainActor
public final class JobQueue: ObservableObject {
    @Published public private(set) var jobs: [Job] = []
    @Published public var speakers: SpeakerSetting = .auto
    @Published public var language: LanguageOption = LanguageOption.all[0]
    @Published public var outputFolder: URL? {
        didSet { if persistOutputFolder { UserDefaults.standard.set(outputFolder?.path, forKey: "outputFolder") } }
    }
    /// The headless CLI overrides the folder for one run without touching the saved preference.
    public var persistOutputFolder = true

    public let models: ModelStore
    let engine: ArgmaxEngine
    private var runner: Task<Void, Never>?
    /// Called on the main actor when the queue drains (the app uses it to get the user's attention).
    public var onQueueIdle: (() -> Void)?

    public init(engine: ArgmaxEngine, models: ModelStore) {
        self.engine = engine
        self.models = models
        if let p = UserDefaults.standard.string(forKey: "outputFolder") { outputFolder = URL(fileURLWithPath: p) }
    }

    public func add(_ urls: [URL]) {
        for url in urls where !url.hasDirectoryPath {
            jobs.append(Job(url: url, speakers: speakers, language: language))
        }
        models.prepare()
        pump()
    }

    public func cancel(_ job: Job) {
        job.task?.cancel()
        if job.status == .queued { job.status = .cancelled }
    }

    public func retry(_ job: Job) {
        guard job.status.isFinished else { return }
        job.status = .queued
        job.detail = ""
        models.prepare()
        pump()
    }

    public func remove(_ job: Job) {
        cancel(job)
        jobs.removeAll { $0.id == job.id }
    }

    public func clearFinished() { jobs.removeAll { $0.status.isFinished } }

    private func pump() {
        guard runner == nil else { return }
        runner = Task { [weak self] in
            while let self, let next = self.jobs.first(where: { $0.status == .queued }) {
                let t = Task { await self.run(next) }
                next.task = t
                await t.value
                next.task = nil
            }
            self?.runner = nil
            self?.onQueueIdle?()
        }
    }

    // MARK: pipeline

    private func run(_ job: Job) async {
        // Keep the Mac awake for the whole job: a 1-hour recording must not be interrupted by idle sleep.
        let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Transcribing \(job.url.lastPathComponent)")
        defer { ProcessInfo.processInfo.endActivity(activity) }
        job.startedAt = Date()
        do {
            job.status = .extracting(0)
            let (samples, duration) = try await AudioExtractor.extract(url: job.url) { f in
                Task { @MainActor in job.status = .extracting(f) }
            }
            try Task.checkCancellation()

            // Wait for models (first-run download may still be going; Retry in UI continues it).
            job.status = .waitingForModels
            while !models.isReady {
                try Task.checkCancellation()
                if case .failed(let m) = models.phase { throw JobError.models(m) }
                try await Task.sleep(nanoseconds: 500_000_000)
            }

            job.status = .transcribing(0)
            let engine = self.engine
            let lang = job.language.code
            let transcription = try await engine.transcribe(samples: samples, language: lang, duration: duration) { f in
                Task { @MainActor in if case .transcribing = job.status { job.status = .transcribing(f) } }
            }
            try Task.checkCancellation()
            let words = TextCleanup.collapseRepeats(transcription.words)
            guard !words.isEmpty else { throw JobError.noSpeech }

            job.status = .diarizing
            let spans = try await engine.diarize(samples: samples, speakers: job.speakers.count)
            try Task.checkCancellation()

            if let dir = ProcessInfo.processInfo.environment["WS_DEBUG_DIR"] {
                let dump = ["spans": spans.map { [$0.start, $0.end, Double($0.speaker)] },
                            "words": transcription.words.map { ["s": $0.start, "e": $0.end, "t": $0.text] as [String: Any] }] as [String: Any]
                if let d = try? JSONSerialization.data(withJSONObject: dump) {
                    try? d.write(to: URL(fileURLWithPath: dir).appendingPathComponent(job.url.deletingPathExtension().lastPathComponent + ".debug.json"))
                }
            }
            job.status = .writing
            let turns = SpeakerAssigner.turns(words: words, spans: spans)
            let found = Set(turns.map(\.speaker)).count
            let meta = TranscriptMetadata(
                fileName: job.url.lastPathComponent, duration: duration,
                model: engine.whisperVariant, language: transcription.language,
                speakerCount: job.speakers.count ?? found,
                speakerMode: job.speakers.count == nil ? "auto-detected; \(found) heard in transcript" : "fixed; \(found) heard in transcript"
            )
            let md = MarkdownWriter.render(turns: turns, meta: meta)
            let out = try MarkdownWriter.write(md, sourceURL: job.url, folder: outputFolder)
            job.status = .done(out)
        } catch is CancellationError {
            job.status = .cancelled
        } catch {
            job.status = .failed(error.localizedDescription)
        }
    }
}

enum JobError: LocalizedError {
    case models(String), noSpeech
    var errorDescription: String? {
        switch self {
        case .models(let m): return "Models unavailable: \(m)"
        case .noSpeech: return "No speech was recognised in this file."
        }
    }
}
