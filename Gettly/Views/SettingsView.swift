import AVFoundation
import Speech
import SwiftUI
import UIKit

struct SettingsView: View {
    @AppStorage("theme") private var theme = "System"
    @AppStorage("taskColor") private var taskColor = TaskColor.purple.rawValue
    @AppStorage("defaultReminderMinutes") private var reminderMinutes = 9 * 60
    @AppStorage("autoExecuteVoice") private var autoExecute = false
    @AppStorage("haptics") private var haptics = true

    var body: some View {
        NavigationStack {
            Form {
                Section("Appearance") {
                    Picker("Theme", selection: $theme) {
                        ForEach(["System", "Light", "Dark"], id: \.self) { Text($0).tag($0) }
                    }
                    Picker("Default task color", selection: $taskColor) {
                        ForEach(TaskColor.allCases) { Text($0.rawValue.capitalized).tag($0.rawValue) }
                    }
                    Toggle("Haptic feedback", isOn: $haptics)
                }
                Section("Reminders") {
                    DatePicker("Default time", selection: reminderTime, displayedComponents: .hourAndMinute)
                    SystemSettingsButton(title: "Manage notification permissions")
                    Text("Gettly requests permission when you schedule your first reminder. On supported iOS versions, system alarms have separate permission.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section {
                    NavigationLink("Voice Shortcuts") {
                        ScrollView { VoiceShortcutGuide().padding(22) }
                            .background(Palette.canvas)
                            .navigationTitle("Voice Shortcuts")
                    }
                    Toggle("Run clear voice commands", isOn: $autoExecute)
                } header: {
                    Text("Voice capture")
                } footer: {
                    Text("Clear single task and reminder commands can run when capture stops. Alarms, task changes, and uncertain commands always ask for confirmation.")
                }
                Section("About") {
                    LabeledContent("Gettly", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
                    Text("Your board, notes, and recordings are stored on this device. When available, Gettly uses on-device speech recognition. Otherwise, Apple’s Speech service may need a connection.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
        }
    }

    private var reminderTime: Binding<Date> {
        Binding(get: {
            Calendar.current.date(bySettingHour: reminderMinutes / 60, minute: reminderMinutes % 60, second: 0, of: .now) ?? .now
        }, set: {
            let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
            reminderMinutes = (parts.hour ?? 9) * 60 + (parts.minute ?? 0)
        })
    }
}

struct VoiceShortcutGuide: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            guide("Permissions", "Start voice capture once and allow Microphone and Speech Recognition when prompted. If you declined, open Gettly’s iOS settings.")
            SystemSettingsButton(title: "Open Gettly settings")
            guide("Shortcuts and Siri", "In Shortcuts, search for the Gettly action Start Voice Capture. Run it there, or say “Siri, start voice capture in Gettly.”")
            guide("Back Tap", "Create a shortcut containing Gettly’s Start Voice Capture action. Go to Settings → Accessibility → Touch → Back Tap and assign it to Double Tap or Triple Tap.")
            guide("Action Button", "On an iPhone with an Action Button, go to Settings → Action Button, select Shortcut, then choose the shortcut you created. Press and hold the Action Button.")
            guide("Side Button", "The triple-click Side Button gesture is reserved for Apple’s Accessibility Shortcut options. For a hardware shortcut to Gettly, use the Action Button if your iPhone has one, or Back Tap. Gettly does not register as a default Side Button conversational app.")
            guide("Lock screen", "iOS may ask you to unlock before opening Gettly. Listening starts after the capture screen opens in the foreground and the permissions are available.")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func guide(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Text(body).font(.subheadline).foregroundStyle(.secondary)
        }
    }
}

private struct SystemSettingsButton: View {
    @Environment(\.openURL) private var openURL
    let title: String

    var body: some View {
        Button(title, systemImage: "arrow.up.right.square") {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        }
    }
}
