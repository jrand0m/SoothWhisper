import Foundation
import WhisperKit
import SpeakerKit
import ArgmaxCore

public enum EngineError: LocalizedError {
    case notLoaded(String)
    public var errorDescription: String? {
        switch self { case .notLoaded(let what): return "\(what) is not loaded yet." }
    }
}

/// Real backend: WhisperKit (Core ML Whisper) + SpeakerKit (pyannote Core ML).
/// Models live in ~/Library/Application Support/SoothWhisper/Models and are the only thing downloaded.
public final class ArgmaxEngine: ModelProvisioner, @unchecked Sendable {
    public static let whisperRepo = "argmaxinc/whisperkit-coreml"
    public static let speakerRepo = "argmaxinc/speakerkit-coreml"

    private let lock = NSLock()
    private var _variant: String
    private var whisper: WhisperKit?
    private var pyannote: SpeakerKitDiarizer?
    /// Energy-VAD chunking of long audio. Off by default: it dropped quiet speech in testing.
    public var useVAD = ProcessInfo.processInfo.environment["WS_CHUNKING"] == "vad"
    public let supportDir: URL
    public let downloadBase: URL

    public init(variant: String, supportDir: URL? = nil) {
        _variant = variant
        let dir = supportDir ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SoothWhisper", isDirectory: true)
        self.supportDir = dir
        self.downloadBase = dir.appendingPathComponent("Models", isDirectory: true)
        try? FileManager.default.createDirectory(at: downloadBase, withIntermediateDirectories: true)
    }

    private func getWhisper() -> WhisperKit? { lock.withLock { whisper } }
    private func setWhisper(_ k: WhisperKit?) { lock.withLock { whisper = k } }
    private func getPyannote() -> SpeakerKitDiarizer? { lock.withLock { pyannote } }
    private func setPyannote(_ d: SpeakerKitDiarizer?) { lock.withLock { pyannote = d } }

    public var whisperVariant: String { lock.withLock { _variant } }
    public func setWhisperVariant(_ variant: String) {
        lock.withLock { _variant = variant; whisper = nil }
    }

    // MARK: install markers (a completed download is recorded so launch needs no network)

    private func marker(_ c: ModelComponent) -> URL {
        let name = c == .whisper ? "whisper-\(whisperVariant)" : "diarizer"
        return supportDir.appendingPathComponent("installed-\(name).json")
    }

    public func isInstalled(_ c: ModelComponent) -> Bool {
        guard let data = try? Data(contentsOf: marker(c)),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: String],
              let path = obj["folder"] else { return false }
        return FileManager.default.fileExists(atPath: path)
    }

    private func writeMarker(_ c: ModelComponent, folder: URL) throws {
        let data = try JSONSerialization.data(withJSONObject: ["folder": folder.path])
        try data.write(to: marker(c), options: .atomic)
    }

    private func installedFolder(_ c: ModelComponent) -> URL? {
        guard let data = try? Data(contentsOf: marker(c)),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: String],
              let path = obj["folder"] else { return nil }
        return URL(fileURLWithPath: path)
    }

    // MARK: download

    private func repoDir(_ repo: String) -> URL {
        downloadBase.appendingPathComponent("models").appendingPathComponent(repo)
    }

    public func download(_ c: ModelComponent, progress: @escaping @Sendable (Double) -> Void) async throws {
        switch c {
        case .whisper:
            let folder = try await WhisperKit.download(
                variant: whisperVariant, downloadBase: downloadBase, from: Self.whisperRepo, token: TokenStore.read()
            ) { p in progress(p.fractionCompleted) }
            try await verifyOrPurge(repo: Self.whisperRepo, folders: [whisperVariant], component: .whisper)
            try writeMarker(.whisper, folder: folder)
        case .diarizer:
            let cfg = PyannoteConfig(downloadBase: downloadBase.path, modelRepo: Self.speakerRepo, modelToken: TokenStore.read(),
                                     download: true, load: false, verbose: false)
            let d = try Self.makeDiarizer(cfg)
            try await (d as ModelManager).downloadModels(progressCallback: { p in progress(p.fractionCompleted) })
            let infos = [ModelInfo.segmenter(), ModelInfo.embedder(), ModelInfo.plda()]
            let folders = infos.map { "\($0.name)/\($0.version ?? "")/\($0.variant ?? "")" }
            try await verifyOrPurge(repo: Self.speakerRepo, folders: folders, component: .diarizer)
            try writeMarker(.diarizer, folder: d.modelFolder ?? repoDir(Self.speakerRepo))
        }
    }

    /// Compares local files with the server listing; on mismatch removes the bad copy (and its hub
    /// metadata) so the next attempt fetches it cleanly, then throws so the retry loop runs.
    private func verifyOrPurge(repo: String, folders: [String], component: ModelComponent) async throws {
        do {
            try await HFManifest.verify(repo: repo, folders: folders, localRoot: repoDir(repo))
        } catch let e as IncompleteDownloadError {
            // Remove only the bad files (and their hub metadata); everything already fetched is kept,
            // so the next attempt downloads just what is missing.
            let root = repoDir(repo)
            for path in e.missing {
                try? FileManager.default.removeItem(at: root.appendingPathComponent(path))
                let meta = root.appendingPathComponent(".cache/huggingface/download/\(path)")
                try? FileManager.default.removeItem(at: meta.appendingPathExtension("metadata"))
                try? FileManager.default.removeItem(at: meta.appendingPathExtension("incomplete"))
            }
            throw e
        }
    }

    private static func makeDiarizer(_ cfg: PyannoteConfig) throws -> SpeakerKitDiarizer {
        // (throws kept for API symmetry)
        SpeakerKitDiarizer.pyannote(config: cfg)
    }

    public func load(_ c: ModelComponent) async throws {
        switch c {
        case .whisper:
            guard let folder = installedFolder(.whisper) else { throw EngineError.notLoaded("Whisper model files") }
            let kit = try await WhisperKit(
                downloadBase: downloadBase, modelRepo: Self.whisperRepo, modelFolder: folder.path,
                verbose: false, logLevel: .none, prewarm: true, load: true, download: true
            )
            setWhisper(kit)
        case .diarizer:
            let cfg = PyannoteConfig(downloadBase: downloadBase.path, modelRepo: Self.speakerRepo,
                                     download: true, load: false, verbose: false)
            let d = try Self.makeDiarizer(cfg)
            try await d.loadModels()
            setPyannote(d)
        }
    }

    public func delete(_ c: ModelComponent) throws {
        try? FileManager.default.removeItem(at: marker(c))
        switch c {
        case .whisper:
            setWhisper(nil)
            let repo = repoDir(Self.whisperRepo)
            try? FileManager.default.removeItem(at: repo.appendingPathComponent(whisperVariant))
            try? FileManager.default.removeItem(at: repo.appendingPathComponent(".cache/huggingface/download/\(whisperVariant)"))
            // tokenizer cache for the model family
            try? FileManager.default.removeItem(at: downloadBase.appendingPathComponent("models/openai"))
        case .diarizer:
            setPyannote(nil)
            try? FileManager.default.removeItem(at: repoDir(Self.speakerRepo))
        }
    }

    // MARK: transcription

    public func transcribe(
        samples: [Float], language: String?, duration: Double,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> Transcription {
        let kit = getWhisper()
        guard let kit else { throw EngineError.notLoaded("Whisper") }
        var language = language
        if language == nil { language = try await detectLanguage(kit: kit, samples: samples) }
        var options = DecodingOptions(
            task: .transcribe, language: language, temperature: 0.0,
            skipSpecialTokens: true, wordTimestamps: true,
            chunkingStrategy: useVAD ? .vad : nil
        )
        options.detectLanguage = false
        let results = try await kit.transcribe(
            audioArray: samples, decodeOptions: options,
            callback: { _ in Task.isCancelled ? false : nil },
            segmentCallback: { segs in
                if let end = segs.map(\.end).max(), duration > 0 { progress(min(1, Double(end) / duration)) }
            }
        )
        try Task.checkCancellation()
        var words: [TranscriptWord] = []
        for r in results {
            for seg in r.segments {
                if let ws = seg.words, !ws.isEmpty {
                    words += ws.map { TranscriptWord(start: Double($0.start), end: Double($0.end), text: $0.word) }
                } else {
                    words.append(TranscriptWord(start: Double(seg.start), end: Double(seg.end), text: seg.text))
                }
            }
        }
        words.sort { $0.start < $1.start }
        let lang = results.first?.language ?? language ?? "?"
        return Transcription(language: lang, words: words)
    }

    /// Whisper's own detection looks at the first 30 s only, which is often silence or noise (a noisy
    /// start was detected as English). Vote across the loudest 30 s windows spread over the file.
    func detectLanguage(kit: WhisperKit, samples: [Float]) async throws -> String? {
        let win = 30 * Int(AudioExtractor.sampleRate)
        guard samples.count > win / 2 else { return nil }
        let parts = 12
        var windows: [(start: Int, energy: Float)] = []
        for i in 0..<parts {
            let start = min(samples.count - 1, i * samples.count / parts)
            let end = min(samples.count, start + win)
            var sum: Float = 0
            for j in stride(from: start, to: end, by: 16) { sum += samples[j] * samples[j] }
            windows.append((start, sum / Float(max(1, (end - start) / 16))))
        }
        let chosen = windows.sorted { $0.energy > $1.energy }.prefix(5)
        var votes: [String: (count: Int, score: Float)] = [:]
        for w in chosen {
            try Task.checkCancellation()
            let chunk = Array(samples[w.start..<min(samples.count, w.start + win)])
            let r = try await kit.detectLangauge(audioArray: chunk)
            var v = votes[r.language] ?? (0, 0)
            v.count += 1; v.score += r.langProbs[r.language] ?? 0
            votes[r.language] = v
        }
        return votes.max { ($0.value.count, $0.value.score) < ($1.value.count, $1.value.score) }?.key
    }

    // MARK: diarization

    public func diarize(samples: [Float], speakers: Int?) async throws -> [SpeakerSpan] {
        let d = getPyannote()
        guard let d else { throw EngineError.notLoaded("Speaker model") }
        let opts = PyannoteDiarizationOptions(numberOfSpeakers: speakers)
        let result = try await d.diarize(audioArray: samples, options: opts, progressCallback: nil)
        return result.segments.compactMap { seg in
            guard let id = seg.speaker.speakerId else { return nil }
            return SpeakerSpan(start: Double(seg.startTime), end: Double(seg.endTime), speaker: id)
        }
    }
}
