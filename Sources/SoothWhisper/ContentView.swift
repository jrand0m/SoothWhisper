import SwiftUI
import UniformTypeIdentifiers
import ScribeCore

struct ContentView: View {
    @EnvironmentObject var queue: JobQueue
    @EnvironmentObject var models: ModelStore
    @State private var targeted = false

    var body: some View {
        VStack(spacing: 0) {
            controls
            Divider()
            ModelBanner()
            Divider()
            ZStack {
                if queue.jobs.isEmpty { dropHint } else { list }
                if targeted {
                    RoundedRectangle(cornerRadius: 12).strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8]))
                        .background(Color.accentColor.opacity(0.08)).padding(8).allowsHitTesting(false)
                }
            }
        }
        .dropDestination(for: URL.self, action: { urls, _ in queue.add(urls); return !urls.isEmpty }, isTargeted: { targeted = $0 })
    }

    var controls: some View {
        HStack(spacing: 14) {
            Picker("Speakers", selection: $queue.speakers) {
                ForEach(SpeakerSetting.all) { Text($0.label).tag($0) }
            }.frame(width: 190)
            Picker("Language", selection: $queue.language) {
                ForEach(LanguageOption.all) { Text($0.name).tag($0) }
            }.frame(width: 210)
            Spacer()
            Button { chooseOutput() } label: {
                Label(queue.outputFolder?.lastPathComponent ?? "Next to source", systemImage: "folder")
            }.help("Output folder")
            if queue.outputFolder != nil {
                Button { queue.outputFolder = nil } label: { Image(systemName: "xmark.circle") }.buttonStyle(.borderless).help("Write next to each source file")
            }
            Button { addFiles() } label: { Label("Add…", systemImage: "plus") }
        }
        .padding(12)
    }

    var dropHint: some View {
        VStack(spacing: 10) {
            Image(systemName: "waveform.badge.mic").font(.system(size: 44)).foregroundStyle(.secondary)
            Text("Drop audio or video files here").font(.title3)
            Text("Transcripts with speaker labels are saved as Markdown.").foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    var list: some View {
        VStack(spacing: 0) {
            List {
                ForEach(queue.jobs) { JobRow(job: $0) }
            }
            HStack {
                Spacer()
                Button("Clear finished") { queue.clearFinished() }.disabled(!queue.jobs.contains { $0.status.isFinished })
            }.padding(8)
        }
    }

    func addFiles() {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true
        p.canChooseDirectories = false
        p.allowedContentTypes = [.audio, .movie, .audiovisualContent, UTType(filenameExtension: "qta") ?? .audio]
        if p.runModal() == .OK { queue.add(p.urls) }
    }

    func chooseOutput() {
        let p = NSOpenPanel()
        p.canChooseFiles = false; p.canChooseDirectories = true; p.canCreateDirectories = true
        if p.runModal() == .OK { queue.outputFolder = p.url }
    }
}

struct JobRow: View {
    @EnvironmentObject var queue: JobQueue
    @ObservedObject var job: Job

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(color).frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(job.url.lastPathComponent).lineLimit(1)
                if job.status.isActive, let start = job.startedAt {
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        Text("\(summary) · \(elapsed(ctx.date.timeIntervalSince(start)))").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                } else {
                    Text(summary).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                if let f = fraction { ProgressView(value: f) } else if job.status.isActive { ProgressView().controlSize(.small) }
            }
            Spacer()
            actions
        }.padding(.vertical, 4)
    }

    func elapsed(_ t: TimeInterval) -> String {
        let s = Int(t); return String(format: "%d:%02d elapsed", s / 60, s % 60)
    }

    var fraction: Double? {
        switch job.status {
        case .extracting(let f), .transcribing(let f): return f
        default: return nil
        }
    }

    var summary: String {
        let spk = "\(job.speakers.label) · \(job.language.name)"
        switch job.status {
        case .queued: return "Queued · \(spk)"
        case .extracting(let f): return "Extracting audio… \(Int(f * 100))%"
        case .waitingForModels: return "Waiting for models…"
        case .transcribing(let f): return "Transcribing… \(Int(f * 100))%"
        case .diarizing: return "Identifying speakers…"
        case .writing: return "Writing Markdown…"
        case .done(let u): return "Saved \(u.lastPathComponent)"
        case .failed(let m): return "Failed: \(m)"
        case .cancelled: return "Cancelled"
        }
    }

    var icon: String {
        switch job.status {
        case .done: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.triangle.fill"
        case .cancelled: return "slash.circle"
        case .queued: return "clock"
        default: return "waveform"
        }
    }
    var color: Color {
        switch job.status {
        case .done: return .green
        case .failed: return .red
        default: return .secondary
        }
    }

    @ViewBuilder var actions: some View {
        switch job.status {
        case .done(let url):
            Button("Open") { NSWorkspace.shared.open(url) }
            Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: { Image(systemName: "magnifyingglass") }.help("Reveal in Finder")
        case .failed, .cancelled:
            Button("Retry") { queue.retry(job) }
        default:
            Button("Cancel") { queue.cancel(job) }
        }
        if job.status.isFinished {
            Button { queue.remove(job) } label: { Image(systemName: "xmark") }.buttonStyle(.borderless)
        }
    }
}

struct ModelBanner: View {
    @EnvironmentObject var models: ModelStore
    @EnvironmentObject var queue: JobQueue
    @State private var showLog = false
    @State private var variant = UserDefaults.standard.string(forKey: "whisperVariant") ?? WhisperModelOption.defaultID

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                statusView
                Spacer()
                Menu {
                    Picker("Model", selection: $variant) {
                        ForEach(WhisperModelOption.all) { Text("\($0.title) — \($0.detail)").tag($0.id) }
                    }
                    Divider()
                    Button("Re-download models", role: .destructive) { models.redownload() }
                    Button(showLog ? "Hide log" : "Show log") { showLog.toggle() }
                } label: { Label("Models", systemImage: "cpu") }
                .menuStyle(.borderlessButton).fixedSize()
                .onChange(of: variant) { _, v in
                    UserDefaults.standard.set(v, forKey: "whisperVariant")
                    models.switchVariant(v)
                }
            }
            if showLog {
                ScrollView { Text(models.log.joined(separator: "\n")).font(.caption.monospaced()).frame(maxWidth: .infinity, alignment: .leading) }
                    .frame(height: 80)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(background)
    }

    var background: Color {
        if case .failed = models.phase { return Color.red.opacity(0.12) }
        return Color.secondary.opacity(0.06)
    }

    @ViewBuilder var statusView: some View {
        switch models.phase {
        case .checking:
            HStack { ProgressView().controlSize(.small); Text("Checking models…") }
        case .needsDownload:
            HStack { Text("Models not downloaded."); Button("Download") { models.prepare() } }
        case .downloading(let step, let f, let attempt):
            HStack {
                ProgressView(value: f).frame(width: 220)
                Text("Downloading \(step.lowercased()) \(Int(f * 100))%" + (attempt > 1 ? " (attempt \(attempt))" : ""))
                Button("Cancel") { models.cancel() }
            }
        case .waitingToRetry(let step, let attempt, let max, let secs, let message):
            HStack {
                ProgressView().controlSize(.small)
                Text("\(step) download failed (\(message)). Retrying in \(secs) s — attempt \(attempt + 1) of \(max).").lineLimit(2)
                Button("Cancel") { models.cancel() }
            }
        case .loading(let s):
            HStack { ProgressView().controlSize(.small); Text(s).lineLimit(2) }
        case .ready:
            Label("Models ready", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
        case .failed(let message):
            HStack {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                Text(message).lineLimit(3)
                Button("Retry") { models.retry() }.keyboardShortcut(.defaultAction)
                    .help("Continue where it stopped; files already downloaded are kept")
                if let smaller = WhisperModelOption.smaller(than: variant) {
                    Button("Try smaller model") { variant = smaller.id }
                        .help("Switch to \(smaller.title) (\(smaller.detail))")
                }
                Button("Cancel") { models.dismissError() }
            }
        }
    }
}
