import AVFoundation
import Combine
import SwiftUI
import UIKit

struct VoiceCaptureView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @EnvironmentObject private var store: BoardStore
    @StateObject private var capture = VoiceCapture()
    @AppStorage("autoExecuteVoice") private var autoExecute = false
    @AppStorage("defaultReminderMinutes") private var defaultMinutes = 540
    @AppStorage("taskColor") private var defaultColor = TaskColor.purple.rawValue
    @State private var review: VoiceReview?
    @State private var saving = false
    @State private var attemptedAuto = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    status
                    transcript
                    controls
                }
                .padding(22)
            }
            .background(Palette.canvas)
            .navigationTitle("Voice capture")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { close() }.disabled(saving || store.busy)
                }
            }
            .task(id: scenePhase) {
                if scenePhase == .active, capture.phase == .idle, capture.issue == nil {
                    await capture.start()
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { capture.wentToBackground() }
            }
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { notification in
                if notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue {
                    capture.stop()
                }
            }
            .onChange(of: capture.phase) { _, phase in
                guard phase == .review, capture.issue == nil, !attemptedAuto else { return }
                attemptedAuto = true
                let draft = prepare()
                if autoExecute, draft.commands.count == 1, let item = draft.commands.first,
                   !item.command.needsReview, [.task, .reminder].contains(item.command.action) {
                    execute([item])
                } else if draft.commands.contains(where: { $0.command.action != .note }) {
                    review = draft
                }
            }
            .sheet(item: $review) { draft in
                CommandReview(draft: draft, commit: execute).environmentObject(store)
            }
            .modifier(StoreError())
        }
        .interactiveDismissDisabled()
    }

    private var status: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Image(systemName: capture.phase == .listening ? "mic.fill" : "waveform")
                    .font(.title2).foregroundStyle(capture.phase == .listening ? Color.red : Palette.accent)
                Text(phaseTitle).font(Palette.display(.title)).accessibilityAddTraits(.isHeader)
            }
            if capture.phase == .listening || capture.phase == .paused {
                HStack(spacing: 5) {
                    ForEach(0..<21) { index in
                        let gain = 0.28 + 0.72 * abs(sin(Double(index) * 1.37 + Double(capture.level) * 5))
                        Capsule().fill(Palette.accent.opacity(index.isMultiple(of: 3) ? 0.5 : 0.85))
                            .frame(maxWidth: 5).frame(height: 4 + 44 * capture.level * CGFloat(gain))
                    }
                }
                .frame(height: 50).accessibilityHidden(true)
                Text("Voice is recorded only while Gettly is open. Capture ends after 55 seconds.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if capture.phase == .requesting {
                Text("Microphone access records your voice. Speech Recognition turns it into text.")
                    .foregroundStyle(.secondary)
            }
            if let issue = capture.issue {
                Text(issue).font(.subheadline)
                if capture.needsSettings {
                    Button("Open Gettly Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                }
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 20))
    }

    private var phaseTitle: String {
        switch capture.phase {
        case .idle: "Ready to listen"
        case .requesting: "Preparing microphone"
        case .listening: "Listening"
        case .paused: "Paused"
        case .finishing: "Finishing transcript"
        case .review: "Review your capture"
        }
    }

    private var transcript: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Transcript").font(.headline)
            if capture.phase == .review {
                TextEditor(text: $capture.transcript)
                    .frame(minHeight: 180).padding(10)
                    .scrollContentBackground(.hidden)
                    .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16))
                    .accessibilityLabel("Editable transcript")
            } else {
                Text(capture.transcript.isEmpty ? "Your words will appear here." : capture.transcript)
                    .foregroundStyle(capture.transcript.isEmpty ? .secondary : .primary)
                    .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading).padding(16)
                    .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16))
                    .textSelection(.enabled)
            }
        }
    }

    @ViewBuilder private var controls: some View {
        switch capture.phase {
        case .idle:
            Button("Start listening", systemImage: "mic.fill") { Task { await capture.start() } }
                .buttonStyle(.borderedProminent).controlSize(.large)
        case .requesting, .finishing:
            ProgressView()
        case .paused, .listening:
            HStack {
                Button(capture.phase == .paused ? "Resume" : "Pause",
                       systemImage: capture.phase == .paused ? "play.fill" : "pause.fill") {
                    if capture.phase == .paused { capture.resume() } else { capture.pause() }
                }
                .buttonStyle(.bordered)
                Button("Stop", systemImage: "stop.fill", action: capture.stop)
                    .buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
        case .review:
            VStack(alignment: .leading, spacing: 10) {
                Button("Review voice commands", systemImage: "checklist") { review = prepare() }
                    .buttonStyle(.borderedProminent)
                    .disabled(capture.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Save as note", systemImage: "square.and.pencil") { saveNote() }
                    .buttonStyle(.bordered)
                    .disabled(capture.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if capture.duration > 0 {
                    Button("Save recording only", systemImage: "waveform") { saveRecordingOnly() }
                }
                Button("Record again", systemImage: "arrow.counterclockwise") {
                    capture.reset()
                    attemptedAuto = false
                    Task { await capture.start() }
                }
            }
            .controlSize(.large).disabled(saving || store.busy)
        }
    }

    private func prepare() -> VoiceReview {
        let engine = VoiceCommands(defaultHour: defaultMinutes / 60, defaultMinute: defaultMinutes % 60)
        let commands = engine.parse(capture.transcript).map { command in
            let existing = store.data.tasks.filter { !$0.archived }
            let exact = existing.filter { $0.title.compare(command.title, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
            let partial = existing.filter { $0.title.localizedCaseInsensitiveContains(command.title) }
            let options = exact.isEmpty ? partial : exact
            let columns = store.data.columns.filter { $0.name.caseInsensitiveCompare(command.column ?? "") == .orderedSame }
            return ReviewCommand(command: command, target: options.count == 1 ? options.first?.id : nil,
                                 column: columns.count == 1 ? columns.first?.id : nil,
                                 date: command.date ?? Date.now.addingTimeInterval(3600),
                                 delivery: command.action == .alarm && Alerts.supportsAlarms ? .alarm : .notification)
        }
        return VoiceReview(commands: commands)
    }

    private func execute(_ items: [ReviewCommand]) {
        guard !saving, !store.busy, !items.isEmpty else { return }
        if items.count == 1, let item = items.first, item.command.action == .note {
            saveNote(content: item.command.title)
            return
        }
        saving = true
        Task {
            defer { saving = false }
            var recording: VoiceRecording?
            do {
                var tasks: [BoardTask] = []
                for item in items { tasks.append(try task(for: item)) }
                var saved = try capture.makeRecording(in: store.file.directory)
                saved.taskIDs = tasks.map(\.id)
                recording = saved
                if await store.saveTasks(tasks, recording: saved) { close() }
                else { removeAudio(saved) }
            } catch {
                if let recording { removeAudio(recording) }
                store.error = error.localizedDescription
            }
        }
    }

    private func task(for item: ReviewCommand) throws -> BoardTask {
        let command = item.command
        let columns = store.data.columns
        switch command.action {
        case .move, .complete, .update:
            guard var task = store.data.tasks.first(where: { $0.id == item.target && !$0.archived }) else {
                throw GettlyError.message("Choose the task to change.")
            }
            if command.action == .move {
                guard let column = columns.first(where: { $0.id == item.column }) else {
                    throw GettlyError.message("Choose a destination column.")
                }
                task.columnID = column.id
                task.completed = column.isCompletionColumn
                if !task.completed, task.repeatInterval == .never, task.reminder.map({ $0 <= .now }) == true {
                    task.reminder = nil
                }
            } else if command.action == .complete {
                task.completed = true
                if let column = columns.first(where: \.isCompletionColumn) { task.columnID = column.id }
            } else {
                task.due = item.date
                task.includesTime = true
            }
            return task
        case .task, .reminder, .alarm:
            guard let inbox = columns.first(where: { !$0.isCompletionColumn }) ?? columns.first else {
                throw GettlyError.message("Create a board column before adding a task.")
            }
            let scheduled = command.action != .task
            let title = command.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, !scheduled || item.date > .now else {
                throw GettlyError.message("Enter a title and choose a future time for scheduled alerts.")
            }
            var task = BoardTask(columnID: inbox.id, title: title,
                                 color: command.color ?? TaskColor(rawValue: defaultColor) ?? .purple,
                                 priority: command.priority ?? .normal,
                                 due: scheduled || command.date != nil ? item.date : nil,
                                 includesTime: scheduled || command.hasTime,
                                 reminder: scheduled ? item.date : nil)
            task.alertDelivery = item.delivery
            return task
        case .note:
            throw GettlyError.message("Save a note separately.")
        }
    }

    private func saveNote(content: String? = nil) {
        do {
            let text = content ?? capture.transcript
            let title = String(text.split(whereSeparator: \.isNewline).first.map(String.init)?.prefix(60) ?? "Voice note")
            let note = Note(title: title, content: text)
            var recording = try capture.makeRecording(in: store.file.directory)
            recording.noteID = note.id
            if store.saveNote(note, recording: recording) { close() }
            else { removeAudio(recording) }
        } catch { store.error = error.localizedDescription }
    }

    private func saveRecordingOnly() {
        do {
            let recording = try capture.makeRecording(in: store.file.directory)
            if store.change({ $0.recordings.append(recording) }) { close() }
            else { removeAudio(recording) }
        } catch { store.error = error.localizedDescription }
    }

    private func removeAudio(_ recording: VoiceRecording) {
        if let filename = recording.audioFilename {
            let url = store.file.directory.appendingPathComponent("Recordings").appendingPathComponent(filename)
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func close() {
        capture.reset()
        dismiss()
    }
}

private struct VoiceReview: Identifiable {
    let id = UUID()
    var commands: [ReviewCommand]
}

private struct ReviewCommand: Identifiable {
    let id = UUID()
    var command: VoiceCommand
    var target: UUID?
    var column: UUID?
    var date: Date
    var delivery: AlertDelivery
    var selected = true

    var isValid: Bool {
        if !selected { return true }
        switch command.action {
        case .move: return target != nil && column != nil
        case .complete, .update: return target != nil
        case .reminder, .alarm: return !command.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && date > .now
        case .task, .note: return !command.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }
}

private struct CommandReview: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: BoardStore
    @State var draft: VoiceReview
    let commit: ([ReviewCommand]) -> Void

    var body: some View {
        NavigationStack {
            Form {
                ForEach($draft.commands) { $item in
                    Section(item.command.action == .alarm ? item.delivery.rawValue : item.command.action.rawValue) {
                        if draft.commands.count > 1 {
                            Toggle("Include this task", isOn: $item.selected)
                        }
                        if [.move, .complete, .update].contains(item.command.action) {
                            Text("Heard “\(item.command.title)”").foregroundStyle(.secondary)
                            Picker("Task", selection: $item.target) {
                                Text("Choose a task").tag(nil as UUID?)
                                ForEach(store.data.tasks.filter { !$0.archived }) { Text($0.title).tag(Optional($0.id)) }
                            }
                        } else {
                            TextField(item.command.action == .note ? "Note" : "Title", text: $item.command.title, axis: .vertical)
                        }
                        if item.command.action == .move {
                            Picker("Destination", selection: $item.column) {
                                Text("Choose a column").tag(nil as UUID?)
                                ForEach(store.data.columns) { Text($0.name).tag(Optional($0.id)) }
                            }
                        }
                        if [.reminder, .alarm, .update].contains(item.command.action) || item.command.date != nil {
                            DatePicker("Date and time", selection: $item.date,
                                       displayedComponents: item.command.action == .task && !item.command.hasTime
                                       ? [.date] : [.date, .hourAndMinute])
                        }
                        if item.command.needsReview && [.reminder, .alarm].contains(item.command.action) {
                            Text("Check the date and time before confirming.").font(.footnote).foregroundStyle(.secondary)
                        }
                        if item.command.action == .alarm {
                            if Alerts.supportsAlarms {
                                Picker("Delivery", selection: $item.delivery) {
                                    ForEach(AlertDelivery.allCases) { Text($0.rawValue).tag($0) }
                                }
                            } else {
                                Text("This device schedules a local reminder notification. System alarms require AlarmKit on iOS 26 or later.")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        if let color = item.command.color { LabeledContent("Color", value: color.rawValue.capitalized) }
                        if let priority = item.command.priority { LabeledContent("Priority", value: priority.rawValue.capitalized) }
                    }
                }
            }
            .navigationTitle("Review capture")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Back") { dismiss() }.disabled(store.busy) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Confirm") {
                        let selected = draft.commands.filter(\.selected)
                        dismiss()
                        commit(selected)
                    }
                    .disabled(store.busy || !draft.commands.contains(where: \.selected) || !draft.commands.allSatisfy(\.isValid))
                }
            }
        }
    }
}
