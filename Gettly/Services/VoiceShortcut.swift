import AppIntents
import SwiftUI

@MainActor
final class VoiceRoute: ObservableObject {
    static let shared = VoiceRoute()
    @Published private(set) var request: UUID?
    private init() {}

    func start() { request = UUID() }

    func open(_ url: URL) {
        guard url.scheme == "gettly", url.host == "voice", url.path == "/start" else { return }
        start()
    }

    func consume(_ id: UUID) {
        if request == id { request = nil }
    }
}

struct StartVoiceCaptureIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Voice Capture"
    static let description = IntentDescription("Open Gettly and start transcribing a task, note, or reminder.")
    static let openAppWhenRun = true
    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    static let supportedModes: IntentModes = .foreground(.immediate)
    #endif

    @MainActor
    func perform() async throws -> some IntentResult {
        VoiceRoute.shared.start()
        return .result()
    }
}

struct GettlyShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartVoiceCaptureIntent(), phrases: [
            "Start voice capture in \(.applicationName)",
            "Capture a thought in \(.applicationName)"
        ], shortTitle: "Start Voice Capture", systemImageName: "mic.fill")
    }
}
