import Foundation

public struct TranscriptMetadata: Sendable {
    public var fileName: String
    public var duration: Double
    public var date: Date
    public var model: String
    public var language: String
    public var speakerCount: Int
    public var speakerMode: String
    public init(fileName: String, duration: Double, date: Date = Date(), model: String, language: String, speakerCount: Int, speakerMode: String) {
        self.fileName = fileName; self.duration = duration; self.date = date; self.model = model
        self.language = language; self.speakerCount = speakerCount; self.speakerMode = speakerMode
    }
}

public enum MarkdownWriter {
    public static func timestamp(_ seconds: Double) -> String {
        let t = max(0, Int(seconds.rounded(.down)))
        return String(format: "%02d:%02d:%02d", t / 3600, (t % 3600) / 60, t % 60)
    }

    public static func render(turns: [Turn], meta: TranscriptMetadata) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd HH:mm"
        var out = "# Transcript: \(meta.fileName)\n\n"
        out += "- **File:** \(meta.fileName)\n"
        out += "- **Duration:** \(timestamp(meta.duration))\n"
        out += "- **Transcribed:** \(df.string(from: meta.date))\n"
        out += "- **Model:** Whisper \(meta.model)\n"
        out += "- **Language:** \(meta.language)\n"
        out += "- **Speakers:** \(meta.speakerCount) (\(meta.speakerMode))\n\n---\n\n"
        for t in turns {
            out += "**[\(timestamp(t.start))] Speaker \(t.speaker):** \(t.text)\n\n"
        }
        return out
    }

    /// Writes `<name>.md` into `folder`, never overwriting an existing file.
    public static func write(_ text: String, sourceURL: URL, folder: URL?) throws -> URL {
        let dir = folder ?? sourceURL.deletingLastPathComponent()
        let base = sourceURL.deletingPathExtension().lastPathComponent
        var target = dir.appendingPathComponent("\(base).md")
        var n = 2
        while FileManager.default.fileExists(atPath: target.path) {
            target = dir.appendingPathComponent("\(base) (\(n)).md"); n += 1
        }
        try text.write(to: target, atomically: true, encoding: .utf8)
        return target
    }
}
