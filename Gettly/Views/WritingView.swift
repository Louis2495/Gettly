import AVFoundation
import SwiftUI

struct WritingView: View {
    @EnvironmentObject private var store: BoardStore
    @State private var query = ""
    @State private var selection: Note?
    @State private var deletion: Note?

    private var notes: [Note] {
        store.data.notes.filter { note in
            query.isEmpty || [note.title, note.content, note.category].contains { $0.localizedCaseInsensitiveContains(query) }
        }.sorted { $0.modified > $1.modified }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("A place to think").font(Palette.display(.largeTitle)).accessibilityAddTraits(.isHeader)
                    Text("Write it down or say it out loud.").foregroundStyle(.secondary)
                    HStack(spacing: 12) {
                        Button { selection = Note() } label: {
                            Label("New note", systemImage: "square.and.pencil")
                                .font(.headline).padding(.horizontal, 10).frame(minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent)
                        CaptureButton()
                    }
                    if notes.isEmpty {
                        EmptyMessage(title: "No notes here", detail: "Start with a sentence or save a voice transcript.", icon: "text.alignleft")
                    }
                    ForEach(notes) { note in
                        Button { selection = note } label: {
                            VStack(alignment: .leading, spacing: 7) {
                                Text(note.displayTitle).font(.headline).foregroundStyle(.primary)
                                if !note.content.isEmpty {
                                    Text(note.content).font(.subheadline).lineLimit(3).foregroundStyle(.secondary)
                                }
                                HStack {
                                    Text(note.created.formatted(date: .abbreviated, time: .shortened))
                                    if !note.category.isEmpty { Label(note.category, systemImage: "tag") }
                                }
                                .font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).padding(16)
                            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 17))
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Delete note", systemImage: "trash", role: .destructive) { deletion = note }
                        }
                    }
                    if !store.data.recordings.isEmpty {
                        NavigationLink("Saved recordings") { RecordingsView() }
                    }
                }
                .padding(20)
            }
            .background(Palette.canvas)
            .navigationTitle("Writing")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "Search notes")
            .sheet(item: $selection) { NoteEditor(note: $0).environmentObject(store) }
            .confirmationDialog("Delete this note?", isPresented: Binding(get: { deletion != nil },
                set: { if !$0 { deletion = nil } }), titleVisibility: .visible, presenting: deletion) { note in
                Button("Delete note", role: .destructive) {
                    store.change { data in
                        data.notes.removeAll { $0.id == note.id }
                        for index in data.recordings.indices where data.recordings[index].noteID == note.id {
                            data.recordings[index].noteID = nil
                        }
                    }
                }
            }
            .modifier(StoreError())
        }
    }
}

private struct NoteEditor: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: BoardStore
    @State var note: Note

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                TextField("Note title", text: $note.title).font(Palette.display(.title))
                TextField("Category", text: $note.category).font(.subheadline)
                Text(note.created.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption).foregroundStyle(.secondary)
                Divider()
                ZStack(alignment: .topLeading) {
                    if note.content.isEmpty {
                        Text("Start writing…").padding(.leading, 5).padding(.top, 8)
                            .foregroundStyle(.secondary).allowsHitTesting(false).accessibilityHidden(true)
                    }
                    TextEditor(text: $note.content).scrollContentBackground(.hidden)
                        .accessibilityLabel("Note text")
                }
            }
            .padding(20)
            .background(Palette.canvas)
            .navigationTitle("Note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onChange(of: note) { _, value in
                guard !value.title.isEmpty || !value.content.isEmpty || !value.category.isEmpty
                        || store.data.notes.contains(where: { $0.id == value.id }) else { return }
                var changed = value
                changed.modified = .now
                _ = store.saveNote(changed)
            }
            .modifier(StoreError())
        }
    }
}

private struct RecordingsView: View {
    @EnvironmentObject private var store: BoardStore
    @State private var player: AVAudioPlayer?
    @State private var edited: VoiceRecording?
    @State private var deletion: VoiceRecording?

    var body: some View {
        List(store.data.recordings.reversed()) { recording in
            VStack(alignment: .leading, spacing: 8) {
                Text(recording.transcript.isEmpty ? "Audio recording" : recording.transcript)
                Text(recording.created.formatted(date: .abbreviated, time: .shortened)
                     + " · " + Duration.seconds(recording.duration).formatted(.time(pattern: .minuteSecond)))
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    if let filename = recording.audioFilename {
                        Button("Play", systemImage: "play.fill") { play(filename) }.buttonStyle(.borderless)
                        Button("Stop", systemImage: "stop.fill") { player?.stop() }.buttonStyle(.borderless)
                    }
                    Spacer()
                    Button("Edit transcript", systemImage: "pencil") { edited = recording }.buttonStyle(.borderless)
                }
            }
            .padding(.vertical, 6)
            .swipeActions {
                Button("Delete", systemImage: "trash", role: .destructive) { deletion = recording }
            }
        }
        .confirmationDialog("Delete this recording and its transcript?", isPresented: Binding(
            get: { deletion != nil }, set: { if !$0 { deletion = nil } }),
            titleVisibility: .visible, presenting: deletion) { recording in
            Button("Delete recording", role: .destructive) { delete(recording) }
        }
        .navigationTitle("Recordings")
        .onDisappear { player?.stop() }
        .sheet(item: $edited) { recording in
            TranscriptEditor(recording: recording).environmentObject(store)
        }
        .modifier(StoreError())
    }

    private func delete(_ recording: VoiceRecording) {
        player?.stop()
        guard store.change({ $0.recordings.removeAll { $0.id == recording.id } }),
              let filename = recording.audioFilename else { return }
        let url = store.file.directory.appendingPathComponent("Recordings").appendingPathComponent(filename)
        do {
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        } catch {
            store.error = "Gettly could not remove the audio file: " + error.localizedDescription
        }
    }

    private func play(_ filename: String) {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback)
            player = try AVAudioPlayer(contentsOf: store.file.directory.appendingPathComponent("Recordings").appendingPathComponent(filename))
            guard player?.play() == true else { throw GettlyError.message("The recording could not be played.") }
        } catch { store.error = error.localizedDescription }
    }
}

private struct TranscriptEditor: View {
    @EnvironmentObject private var store: BoardStore
    @Environment(\.dismiss) private var dismiss
    @State var recording: VoiceRecording

    var body: some View {
        NavigationStack {
            TextEditor(text: $recording.transcript)
                .accessibilityLabel("Transcript")
                .padding()
                .navigationTitle("Edit transcript")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            if store.change({ data in
                                if let index = data.recordings.firstIndex(where: { $0.id == recording.id }) {
                                    data.recordings[index] = recording
                                }
                            }) { dismiss() }
                        }
                    }
                }
                .modifier(StoreError())
        }
    }
}
