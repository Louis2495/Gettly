import SwiftUI
import UserNotifications

@main
struct GettlyApp: App {
    @UIApplicationDelegateAdaptor(NotificationDelegate.self) private var notificationDelegate
    @StateObject private var board = BoardStore()
    @StateObject private var route = VoiceRoute.shared
    @AppStorage("theme") private var theme = "System"

    var body: some Scene {
        WindowGroup {
            WorkspaceView()
                .environmentObject(board)
                .environmentObject(route)
                .preferredColorScheme(theme == "Light" ? .light : theme == "Dark" ? .dark : nil)
                .onOpenURL { route.open($0) }
        }
    }
}

final class NotificationDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
}

struct WorkspaceView: View {
    enum Page: String { case tasks = "Board", write = "Write", settings = "Settings" }
    @EnvironmentObject private var board: BoardStore
    @EnvironmentObject private var route: VoiceRoute
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("seenVoiceIntro") private var seenIntro = false
    @State private var page: Page = .tasks
    @State private var capture: CapturePresentation?
    @State private var showIntro = false

    var body: some View {
        TabView(selection: $page) {
            BoardView().tabItem { Label("Board", systemImage: "rectangle.split.3x1") }.tag(Page.tasks)
            WritingView().tabItem { Label("Write", systemImage: "square.and.pencil") }.tag(Page.write)
            SettingsView().tabItem { Label("Settings", systemImage: "gearshape") }.tag(Page.settings)
        }
        .tint(Palette.accent)
        .onChange(of: route.request, initial: true) { _, _ in openCapture() }
        .onChange(of: scenePhase, initial: true) { _, phase in
            openCapture()
            if phase == .active, !seenIntro, capture == nil, route.request == nil { showIntro = true }
        }
        .sheet(isPresented: $showIntro, onDismiss: openCapture) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        Image(systemName: "waveform.circle.fill").font(.system(size: 56)).foregroundStyle(Palette.accent)
                        Text("Catch a thought").font(Palette.display(.largeTitle))
                        Text("Speak a reminder, write a note, or move a task. Gettly turns your voice into something you can act on.")
                            .foregroundStyle(.secondary)
                        VoiceShortcutGuide()
                        Button("Get started") { showIntro = false }
                            .buttonStyle(.borderedProminent).controlSize(.large)
                    }
                    .padding(24)
                }
                .navigationTitle("Welcome to Gettly")
                .navigationBarTitleDisplayMode(.inline)
            }
            .onDisappear { seenIntro = true }
        }
        .fullScreenCover(item: $capture) { _ in
            VoiceCaptureView()
                .environmentObject(board)
        }
    }

    private func openCapture() {
        guard scenePhase == .active, let id = route.request else { return }
        if showIntro {
            showIntro = false
            return
        }
        if capture == nil { capture = CapturePresentation(id: id) }
        route.consume(id)
    }
}

private struct CapturePresentation: Identifiable {
    let id: UUID
}
