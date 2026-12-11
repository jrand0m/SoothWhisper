import Foundation

/// Whisper sometimes falls into a loop on noisy audio ("Вот. Вот. Вот. Вот. …"). Collapse such runs.
public enum TextCleanup {
    static func norm(_ w: TranscriptWord) -> String {
        w.text.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// Any word sequence (1-4 words) repeated more than `keep` times in a row is cut back to `keep` repeats.
    public static func collapseRepeats(_ words: [TranscriptWord], keep: Int = 2, minRun: Int = 4) -> [TranscriptWord] {
        let keys = words.map(norm)
        var out: [TranscriptWord] = []
        var i = 0
        outer: while i < words.count {
            for n in 1...4 where i + n * minRun <= words.count {
                let block = Array(keys[i..<(i + n)])
                if block.allSatisfy({ $0.isEmpty }) { continue }
                var reps = 1
                while i + (reps + 1) * n <= words.count, Array(keys[(i + reps * n)..<(i + (reps + 1) * n)]) == block { reps += 1 }
                if reps >= minRun {
                    out += words[i..<(i + keep * n)]
                    i += reps * n
                    continue outer
                }
            }
            out.append(words[i]); i += 1
        }
        return out
    }
}
