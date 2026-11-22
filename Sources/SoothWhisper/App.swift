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
        _queue = StateObject(wrappedValue: JobQueue(engine: engine, models: store))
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
    }
}
