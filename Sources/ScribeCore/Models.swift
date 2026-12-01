import Foundation

public struct WhisperModelOption: Identifiable, Hashable, Sendable {
    public let id: String          // folder name in argmaxinc/whisperkit-coreml
    public let title: String
    public let detail: String
    public var sizeMB: Int { Int(id.split(separator: "_").last?.replacingOccurrences(of: "MB", with: "") ?? "") ?? 3000 }
    public static let all: [WhisperModelOption] = [
        .init(id: "openai_whisper-large-v3-v20240930_626MB", title: "Large-v3 Turbo (recommended)", detail: "~0.6 GB, best accuracy/speed in testing"),
        .init(id: "openai_whisper-large-v3-v20240930_turbo_632MB", title: "Large-v3 Turbo (ANE-optimised)", detail: "~0.6 GB"),
        .init(id: "openai_whisper-large-v3", title: "Large-v3 (full precision)", detail: "~3 GB, slowest"),
        .init(id: "openai_whisper-large-v3_947MB", title: "Large-v3 (compressed)", detail: "~0.9 GB, skipped speech on noisy audio in testing"),
    ]
    /// The next smaller download than `id`, if any.
    public static func smaller(than id: String) -> WhisperModelOption? {
        let current = all.first { $0.id == id }?.sizeMB ?? Int.max
        return all.filter { $0.sizeMB < current }.max { $0.sizeMB < $1.sizeMB }
    }
    public static let defaultID = "openai_whisper-large-v3-v20240930_626MB"
}

public struct LanguageOption: Identifiable, Hashable, Sendable {
    public let code: String?       // nil = auto-detect
    public let name: String
    public var id: String { code ?? "auto" }
    public static let all: [LanguageOption] = [
        .init(code: nil, name: "Auto-detect"),
        .init(code: "ru", name: "Russian"), .init(code: "en", name: "English"), .init(code: "uk", name: "Ukrainian"),
        .init(code: "es", name: "Spanish"), .init(code: "de", name: "German"), .init(code: "fr", name: "French"),
        .init(code: "it", name: "Italian"), .init(code: "pt", name: "Portuguese"), .init(code: "pl", name: "Polish"),
        .init(code: "nl", name: "Dutch"), .init(code: "tr", name: "Turkish"), .init(code: "ar", name: "Arabic"),
        .init(code: "zh", name: "Chinese"), .init(code: "ja", name: "Japanese"), .init(code: "ko", name: "Korean"),
    ]
}

/// Speaker count: nil = automatic.
public enum SpeakerSetting: Hashable, Sendable, Identifiable {
    case auto
    case fixed(Int)
    public var id: String { count.map(String.init) ?? "auto" }
    public var count: Int? { if case .fixed(let n) = self { return n } else { return nil } }
    public var label: String { count.map { "\($0) speakers" } ?? "Auto" }
    public static let all: [SpeakerSetting] = [.auto] + (2...8).map { .fixed($0) }
}

public struct TranscriptWord: Sendable, Equatable {
    public var start: Double, end: Double
    public var text: String
    public init(start: Double, end: Double, text: String) { self.start = start; self.end = end; self.text = text }
}

public struct SpeakerSpan: Sendable, Equatable {
    public var start: Double, end: Double
    public var speaker: Int
    public init(start: Double, end: Double, speaker: Int) { self.start = start; self.end = end; self.speaker = speaker }
}

public struct Turn: Sendable, Equatable {
    public var start: Double
    public var speaker: Int      // 1-based label
    public var text: String
    public init(start: Double, speaker: Int, text: String) { self.start = start; self.speaker = speaker; self.text = text }
}

public struct Transcription: Sendable {
    public var language: String
    public var words: [TranscriptWord]
    public init(language: String, words: [TranscriptWord]) { self.language = language; self.words = words }
}
