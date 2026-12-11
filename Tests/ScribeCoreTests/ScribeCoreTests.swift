import XCTest
@testable import ScribeCore

// MARK: - fakes

struct FlakyError: LocalizedError { var errorDescription: String? { "connection reset" } }

/// Fails the first `failures` download attempts per component, then succeeds. Tracks installs/deletes.
final class FakeProvisioner: ModelProvisioner, @unchecked Sendable {
    private let lock = NSLock()
    var failures: Int
    var attempts: [ModelComponent: Int] = [:]
    var installed: Set<ModelComponent> = []
    var deleted: [ModelComponent] = []
    var loaded: [ModelComponent] = []
    var hangForever = false
    var whisperVariant = "test"
    init(failures: Int) { self.failures = failures }

    func isInstalled(_ c: ModelComponent) -> Bool { lock.withLock { installed.contains(c) } }
    func setWhisperVariant(_ v: String) { whisperVariant = v }
    func download(_ c: ModelComponent, progress: @escaping @Sendable (Double) -> Void) async throws {
        let n = lock.withLock { attempts[c, default: 0] += 1; return attempts[c]! }
        if hangForever { try await Task.sleep(nanoseconds: 60_000_000_000) }
        progress(0.5)
        let shouldFail = lock.withLock { () -> Bool in if failures > 0 { failures -= 1; return true }; return false }
        _ = n
        if shouldFail { throw FlakyError() }
        progress(1)
        lock.withLock { _ = installed.insert(c) }
    }
    func load(_ c: ModelComponent) async throws { lock.withLock { loaded.append(c) } }
    func delete(_ c: ModelComponent) throws { lock.withLock { installed.remove(c); deleted.append(c) } }
}

let instant = RetryPolicy(maxAttempts: 4, baseDelay: 0, sleep: { _ in })

// MARK: - retry

final class RetryTests: XCTestCase {
    func testBackoffDelaysDoubleAndCap() {
        let p = RetryPolicy(maxAttempts: 6, baseDelay: 2, factor: 2, maxDelay: 10)
        XCTAssertEqual((1...5).map { p.delay(afterAttempt: $0) }, [2, 4, 8, 10, 10])
    }

    func testSucceedsAfterTransientFailures() async throws {
        let counter = Counter()
        let value = try await withRetry(policy: instant) { _ in
            if await counter.next() < 3 { throw FlakyError() }
            return 42
        }
        XCTAssertEqual(value, 42)
        let total = await counter.value
        XCTAssertEqual(total, 3)
    }

    func testGivesUpAfterMaxAttempts() async {
        let counter = Counter()
        do {
            _ = try await withRetry(policy: instant) { _ -> Int in _ = await counter.next(); throw FlakyError() }
            XCTFail("should throw")
        } catch { XCTAssertTrue(error is FlakyError) }
        let total = await counter.value
        XCTAssertEqual(total, 4)
    }

    func testStallWatchdogFiresInsteadOfHanging() async {
        let beat = Heartbeat()
        do {
            _ = try await withStallWatchdog(timeout: 0.3, heartbeat: beat, checkEvery: 0.05) {
                try await Task.sleep(nanoseconds: 30_000_000_000)
            }
            XCTFail("should have stalled")
        } catch { XCTAssertTrue(error is StalledError, "\(error)") }
    }
}

actor Counter {
    private(set) var value = 0
    func next() -> Int { value += 1; return value }
}

// MARK: - model store state machine (first-run download, retry, re-download)

@MainActor
final class ModelStoreTests: XCTestCase {
    func waitFor(_ store: ModelStore, timeout: TimeInterval = 5, _ cond: (ModelPhase) -> Bool) async {
        let end = Date().addingTimeInterval(timeout)
        while !cond(store.phase), Date() < end { try? await Task.sleep(nanoseconds: 10_000_000) }
    }

    func testFirstRunDownloadsBothModelsThenLoads() async {
        let p = FakeProvisioner(failures: 0)
        let store = ModelStore(provisioner: p, retryPolicy: instant)
        store.prepare()
        await waitFor(store) { $0 == .ready }
        XCTAssertEqual(store.phase, .ready)
        XCTAssertEqual(p.installed, [.whisper, .diarizer])
        XCTAssertEqual(p.loaded, [.whisper, .diarizer])
    }

    func testAutomaticRetryRecoversFromFlakyNetwork() async {
        let p = FakeProvisioner(failures: 2)   // first two attempts fail, third succeeds
        let store = ModelStore(provisioner: p, retryPolicy: instant)
        store.prepare()
        await waitFor(store) { $0 == .ready }
        XCTAssertEqual(store.phase, .ready)
        XCTAssertEqual(p.attempts[.whisper], 3)
        XCTAssertTrue(store.log.contains { $0.contains("retrying") })
    }

    func testPersistentFailureEndsInFailedStateThenManualRetrySucceeds() async {
        let p = FakeProvisioner(failures: 4)   // exhausts the 4 automatic attempts
        let store = ModelStore(provisioner: p, retryPolicy: instant)
        store.prepare()
        await waitFor(store) { if case .failed = $0 { return true } else { return false } }
        guard case .failed(let msg) = store.phase else { return XCTFail("expected failed, got \(store.phase)") }
        XCTAssertTrue(msg.contains("connection reset"))
        XCTAssertEqual(p.attempts[.whisper], 4)

        store.retry()                           // the explicit Retry button
        await waitFor(store) { $0 == .ready }
        XCTAssertEqual(store.phase, .ready)
    }

    func testRedownloadDeletesEverythingAndFetchesAgain() async {
        let p = FakeProvisioner(failures: 0)
        let store = ModelStore(provisioner: p, retryPolicy: instant)
        store.prepare()
        await waitFor(store) { $0 == .ready }
        store.redownload()
        await waitFor(store) { $0 == .ready && p.attempts[.whisper] == 2 }
        XCTAssertEqual(Set(p.deleted), [.whisper, .diarizer])
        XCTAssertEqual(p.attempts[.whisper], 2)
        XCTAssertEqual(store.phase, .ready)
    }

    func testHungDownloadIsDetectedAndRetriedNotHung() async {
        let p = FakeProvisioner(failures: 0)
        p.hangForever = true
        let store = ModelStore(provisioner: p, retryPolicy: RetryPolicy(maxAttempts: 2, baseDelay: 0, sleep: { _ in }), stallTimeout: 0.3)
        store.prepare()
        await waitFor(store, timeout: 10) { if case .failed = $0 { return true } else { return false } }
        guard case .failed(let msg) = store.phase else { return XCTFail("expected failed, got \(store.phase)") }
        XCTAssertTrue(msg.lowercased().contains("stalled"))
        XCTAssertEqual(p.attempts[.whisper], 2)
    }
}

// MARK: - speaker assignment + markdown

final class TranscriptTests: XCTestCase {
    func w(_ t: String, _ s: Double, _ e: Double) -> TranscriptWord { TranscriptWord(start: s, end: e, text: " " + t) }

    func testTurnsAlternateAndAreLabelledByFirstAppearance() {
        let words = [w("Привет", 0, 0.5), w("как", 0.6, 0.9), w("дела", 1.0, 1.4),
                     w("Хорошо", 2.0, 2.5), w("спасибо", 2.6, 3.0),
                     w("Отлично", 4.0, 4.5)]
        // diarizer ids 7 and 3 → labels 1 and 2 by order of appearance
        let spans = [SpeakerSpan(start: 0, end: 1.5, speaker: 7), SpeakerSpan(start: 1.9, end: 3.2, speaker: 3), SpeakerSpan(start: 3.9, end: 5, speaker: 7)]
        let turns = SpeakerAssigner.turns(words: words, spans: spans)
        XCTAssertEqual(turns.map(\.speaker), [1, 2, 1])
        XCTAssertEqual(turns[0].text, "Привет как дела")
        XCTAssertEqual(turns[1].start, 2.0)
    }

    func testFlickerIsAbsorbed() {
        let words = [w("a", 0, 1), w("b", 1, 2), w("x", 2, 2.2), w("c", 3, 4), w("d", 4, 5)]
        let spans = [SpeakerSpan(start: 0, end: 2, speaker: 0), SpeakerSpan(start: 2, end: 2.5, speaker: 1), SpeakerSpan(start: 2.5, end: 5, speaker: 0)]
        let turns = SpeakerAssigner.turns(words: words, spans: spans)
        XCTAssertEqual(turns.count, 1)
        XCTAssertEqual(turns[0].text, "a b x c d")
    }

    func testLongMonologueIsSplitAtPausesAndSentenceEnds() {
        var words: [TranscriptWord] = []
        for i in 0..<20 { words.append(w(i == 9 ? "end." : "w", Double(i) * 3, Double(i) * 3 + 0.5)) }   // 3 s apart, sentence end at i=9
        let spans = [SpeakerSpan(start: 0, end: 100, speaker: 0)]
        let turns = SpeakerAssigner.turns(words: words, spans: spans, maxParagraphSeconds: 25, paragraphPause: 5)
        XCTAssertEqual(Set(turns.map(\.speaker)), [1])
        XCTAssertEqual(turns.count, 2)           // split after the first sentence end past 25 s
        let paused = SpeakerAssigner.turns(words: words, spans: spans, maxParagraphSeconds: 1000, paragraphPause: 2)
        XCTAssertEqual(paused.count, 20)          // every 2.5 s gap exceeds the 2 s pause
    }

    func testWordInGapGoesToNearestSpeaker() {
        let spans = [SpeakerSpan(start: 0, end: 1, speaker: 0), SpeakerSpan(start: 5, end: 6, speaker: 1)]
        XCTAssertEqual(SpeakerAssigner.speaker(for: w("x", 4.2, 4.6), in: spans), 1)
    }

    func testMarkdownFormat() {
        let meta = TranscriptMetadata(fileName: "rec.qta", duration: 3725, date: Date(timeIntervalSince1970: 0), model: "large-v3", language: "ru", speakerCount: 2, speakerMode: "fixed")
        let md = MarkdownWriter.render(turns: [Turn(start: 725, speaker: 2, text: "Привет")], meta: meta)
        XCTAssertTrue(md.contains("- **Duration:** 01:02:05"))
        XCTAssertTrue(md.contains("- **Model:** Whisper large-v3"))
        XCTAssertTrue(md.contains("**[00:12:05] Speaker 2:** Привет"))
    }

    func testWriteNeverOverwrites() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let src = dir.appendingPathComponent("a.m4a")
        let first = try MarkdownWriter.write("1", sourceURL: src, folder: nil)
        let second = try MarkdownWriter.write("2", sourceURL: src, folder: nil)
        XCTAssertEqual(first.lastPathComponent, "a.md")
        XCTAssertEqual(second.lastPathComponent, "a (2).md")
    }
}

final class CleanupTests: XCTestCase {
    func w(_ t: String, _ i: Int) -> TranscriptWord { TranscriptWord(start: Double(i), end: Double(i) + 0.5, text: " " + t) }

    func testLoopOfSingleWordIsCollapsed() {
        let words = ["Привет"] + Array(repeating: "Вот.", count: 8) + ["конец"]
        let out = TextCleanup.collapseRepeats(words.enumerated().map { w($1, $0) })
        XCTAssertEqual(out.map { $0.text.trimmingCharacters(in: .whitespaces) }, ["Привет", "Вот.", "Вот.", "конец"])
    }

    func testRepeatedPhraseIsCollapsed() {
        var t = ["a"]; for _ in 0..<5 { t += ["слышишь", "как"] }; t += ["b"]
        let out = TextCleanup.collapseRepeats(t.enumerated().map { w($1, $0) })
        XCTAssertEqual(out.count, 6)   // a + 2x(слышишь как) + b
    }

    func testNormalSpeechUntouched() {
        let t = ["да", "да", "да", "ну", "хорошо", "хорошо"]
        XCTAssertEqual(TextCleanup.collapseRepeats(t.enumerated().map { w($1, $0) }).count, 6)
    }
}
