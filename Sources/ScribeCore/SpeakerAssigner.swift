import Foundation

/// Combines Whisper word timings with diarization spans into speaker turns.
public enum SpeakerAssigner {
    /// Speaker whose span best matches the word: max overlap, else nearest span to the midpoint.
    static func speaker(for word: TranscriptWord, in spans: [SpeakerSpan]) -> Int? {
        guard !spans.isEmpty else { return nil }
        var best: (speaker: Int, overlap: Double)?
        for s in spans {
            if s.start > word.end { break }          // spans are sorted by start
            let overlap = min(word.end, s.end) - max(word.start, s.start)
            if overlap > 0, overlap > (best?.overlap ?? 0) { best = (s.speaker, overlap) }
        }
        if let best { return best.speaker }
        let mid = (word.start + word.end) / 2
        return spans.min { distance(mid, $0) < distance(mid, $1) }?.speaker
    }

    private static func distance(_ t: Double, _ s: SpeakerSpan) -> Double {
        t < s.start ? s.start - t : (t > s.end ? t - s.end : 0)
    }

    /// - Parameters:
    ///   - minTurnWords: turns of at most this many words, wedged between two turns of the same
    ///     other speaker, are absorbed (diarization flicker).
    public static func turns(words: [TranscriptWord], spans: [SpeakerSpan], minTurnWords: Int = 2,
                             maxParagraphSeconds: Double = 25, paragraphPause: Double = 2.5) -> [Turn] {
        let sortedSpans = spans.sorted { $0.start < $1.start }
        // Relabel speakers 1... by first appearance in the transcript.
        var labelOf: [Int: Int] = [:]
        var tagged: [(TranscriptWord, Int)] = []
        var previous = 0
        for w in words where !w.text.trimmingCharacters(in: .whitespaces).isEmpty {
            let raw = speaker(for: w, in: sortedSpans)
            var label = previous
            if let raw {
                if labelOf[raw] == nil { labelOf[raw] = labelOf.count + 1 }
                label = labelOf[raw]!
            } else if label == 0 { label = 1; labelOf[-1] = 1 }
            tagged.append((w, label))
            previous = label
        }
        // Group into runs.
        var runs: [(speaker: Int, words: [TranscriptWord])] = []
        for (w, s) in tagged {
            if runs.last?.speaker == s { runs[runs.count - 1].words.append(w) } else { runs.append((s, [w])) }
        }
        // Absorb flicker.
        var i = 1
        while i < runs.count - 1 {
            if runs[i].words.count <= minTurnWords, (runs[i].words.last!.end - runs[i].words.first!.start) <= 0.8, runs[i - 1].speaker == runs[i + 1].speaker, runs[i].speaker != runs[i - 1].speaker {
                runs[i - 1].words += runs[i].words + runs[i + 1].words
                runs.removeSubrange(i...(i + 1))
            } else { i += 1 }
        }
        return runs.flatMap { run in
            paragraphs(run.words, maxSeconds: maxParagraphSeconds, pause: paragraphPause).map {
                Turn(start: $0.first!.start, speaker: run.speaker, text: join($0))
            }
        }
    }

    /// Splits one speaker's long monologue into readable, separately timestamped lines:
    /// at pauses of `pause` seconds or more, or at a sentence end once `maxSeconds` has elapsed.
    static func paragraphs(_ words: [TranscriptWord], maxSeconds: Double, pause: Double) -> [[TranscriptWord]] {
        var out: [[TranscriptWord]] = []
        var cur: [TranscriptWord] = []
        for w in words {
            if let last = cur.last {
                let gap = w.start - last.end
                let endsSentence = last.text.trimmingCharacters(in: .whitespaces).last.map { ".?!…".contains($0) } ?? false
                if gap >= pause || (endsSentence && w.start - cur[0].start >= maxSeconds) {
                    out.append(cur); cur = []
                }
            }
            cur.append(w)
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    static func join(_ words: [TranscriptWord]) -> String {
        words.map(\.text).joined()
            .replacingOccurrences(of: "  ", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Fallback when diarization is unavailable: a single speaker.
    public static func singleSpeaker(words: [TranscriptWord]) -> [Turn] {
        turns(words: words, spans: [])
    }
}
