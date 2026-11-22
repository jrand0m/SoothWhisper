import AppKit
import ScribeCore

/// Headless mode used by `just app transcribe`: queues the file(s) like a drop would, prints progress, exits.
@MainActor
enum CLIRunner {
    static func runIfRequested(_ queue: JobQueue) {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--transcribe"), i + 1 < args.count else { return }
        func value(_ flag: String) -> String? { args.firstIndex(of: flag).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
        queue.persistOutputFolder = false
        queue.outputFolder = nil
        if let s = value("--speakers"), let n = Int(s) { queue.speakers = .fixed(n) }
        if let l = value("--language") { queue.language = LanguageOption.all.first { $0.code == l } ?? queue.language }
        if let o = value("--out") { queue.outputFolder = URL(fileURLWithPath: o) }
        queue.add([URL(fileURLWithPath: args[i + 1])])
        Task { @MainActor in
            var last = ""
            while true {
                let phase = "models: \(queue.models.phase)"
                if phase != last { print(phase); last = phase; fflush(stdout) }
                var line = ""
                for j in queue.jobs { line += "\(j.url.lastPathComponent): \(j.status)  " }
                if line != last { print(line); fflush(stdout) }
                if queue.jobs.allSatisfy({ $0.status.isFinished }) {
                    let failed = queue.jobs.contains { if case .failed = $0.status { return true }; return false }
                    exit(failed ? 1 : 0)
                }
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }
}
