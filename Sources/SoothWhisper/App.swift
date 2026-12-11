import SwiftUI
import ScribeCore

@main
struct SoothWhisperApp: App {
    @StateObject private var queue: JobQueue

    init() {
        var variant = UserDefaults.standard.string(forKey: "whisperVariant") ?? WhisperModelOption.defaultID
        if let i = CommandLine.arguments.firstIndex(of: "--model"), i + 1 < CommandLine.arguments.count { variant = CommandLine.arguments[i + 1] }
        let engine = ArgmaxEngine(variant: variant)
        let store = ModelStore(provisioner: engine)
        let q = JobQueue(engine: engine, models: store)
        q.onQueueIdle = {
            if !NSApp.isActive { NSApp.requestUserAttention(.informationalRequest) }
        }
        _queue = StateObject(wrappedValue: q)
    }

    var body: some Scene {
        WindowGroup("SoothWhisper") {
            ContentView()
                .environmentObject(queue)
                .environmentObject(queue.models)
                .frame(minWidth: 640, minHeight: 520)
                .onAppear { queue.models.prepare(); CLIRunner.runIfRequested(queue) }
                .onOpenURL { queue.add([$0]) }
        }
        .windowResizability(.contentMinSize)

        Settings { SettingsView() }
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About SoothWhisper") { AboutPanel.show() }
            }
        }
    }
}

enum AboutPanel {
    static func show() {
        let body = NSMutableAttributedString()
        let font = NSFont.systemFont(ofSize: 11)
        func add(_ text: String, link: String? = nil) {
            var attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.labelColor]
            if let link { attrs[.link] = URL(string: link); attrs[.foregroundColor] = NSColor.linkColor }
            body.append(NSAttributedString(string: text, attributes: attrs))
        }
        add("Free, private transcription with speaker labels.\nEverything runs on your Mac. No accounts, no payments, no paywalls, always free.\n\n")
        add("Created by Mykhaylo Stetsyshyn\n")
        add("github.com/jrand0m", link: "https://github.com/jrand0m")
        add("  ·  ")
        add("github.nd0.me", link: "https://github.nd0.me")
        add("\n\nLicense: PolyForm Noncommercial 1.0.0. Free for non-commercial use; commercial use is not permitted.\n")
        add("Source and releases: ")
        add("github.com/jrand0m/SoothWhisper", link: "https://github.com/jrand0m/SoothWhisper")
        add("\n\nBuilt with WhisperKit and SpeakerKit by Argmax (MIT), OpenAI Whisper and pyannote models, downloaded on first run from Hugging Face.")
        let para = NSMutableParagraphStyle(); para.alignment = .center
        body.addAttribute(.paragraphStyle, value: para, range: NSRange(location: 0, length: body.length))
        NSApp.orderFrontStandardAboutPanel(options: [.credits: body])
    }
}
