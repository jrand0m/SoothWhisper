import AVFoundation
import Foundation

public enum AudioExtractionError: LocalizedError {
    case noAudio(String)
    case readerFailed(String)
    public var errorDescription: String? {
        switch self {
        case .noAudio(let n): return "No audio track found in \(n)."
        case .readerFailed(let m): return "Could not read audio: \(m)"
        }
    }
}

/// Decodes any AVFoundation-readable audio/video file to 16 kHz mono Float32 PCM. No ffmpeg.
public enum AudioExtractor {
    public static let sampleRate: Double = 16_000

    public static func extract(
        url: URL,
        progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> (samples: [Float], duration: Double) {
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        guard !tracks.isEmpty else { throw AudioExtractionError.noAudio(url.lastPathComponent) }
        let duration = try await asset.load(.duration).seconds

        let reader = try AVAssetReader(asset: asset)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        // Mix output downmixes all audio tracks and resamples natively.
        let output = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: settings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw AudioExtractionError.readerFailed("unsupported track configuration") }
        reader.add(output)
        guard reader.startReading() else {
            throw AudioExtractionError.readerFailed(reader.error?.localizedDescription ?? "unknown error")
        }

        var samples = [Float]()
        if duration.isFinite, duration > 0 { samples.reserveCapacity(Int(duration * sampleRate) + 4096) }
        var lastReport = 0.0
        while reader.status == .reading {
            try Task.checkCancellation()
            guard let buffer = output.copyNextSampleBuffer() else { break }
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            let length = CMBlockBufferGetDataLength(block)
            let count = length / MemoryLayout<Float>.size
            if count > 0 {
                let start = samples.count
                samples.append(contentsOf: repeatElement(0, count: count))
                samples.withUnsafeMutableBufferPointer { dst in
                    let raw = UnsafeMutableRawPointer(dst.baseAddress! + start)
                    CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: count * MemoryLayout<Float>.size, destination: raw)
                }
            }
            if duration > 0 {
                let f = min(1, Double(samples.count) / sampleRate / duration)
                if f - lastReport > 0.01 { lastReport = f; progress(f) }
            }
        }
        if reader.status == .failed {
            throw AudioExtractionError.readerFailed(reader.error?.localizedDescription ?? "read failed")
        }
        if reader.status == .cancelled { throw CancellationError() }
        progress(1)
        let realDuration = Double(samples.count) / sampleRate
        return (samples, realDuration)
    }
}
