import Foundation
import SwiftUI

@MainActor
final class BoardStore: ObservableObject {
    @Published private(set) var data = BoardData()
    @Published var error: String?
    @Published private(set) var busy = false
    let file: BoardFile
    private let alerts = Alerts()
    private var canWrite = true

    init() {
        let directory = URL.applicationSupportDirectory.appendingPathComponent("Gettly", isDirectory: true)
        file = BoardFile(directory: directory)
        do { data = try file.load() }
        catch {
            canWrite = false
            self.error = "Gettly could not read your saved data. Your original data was preserved. \(error.localizedDescription)"
        }
    }

    @discardableResult
    func change(_ edit: (inout BoardData) -> Void) -> Bool {
        guard canWrite else {
            error = "Your board could not be opened. Close and reopen Gettly before editing."
            return false
        }
        var updated = data
        edit(&updated)
        do {
            try file.save(updated)
            data = updated
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    func saveTasks(_ tasks: [BoardTask], moving move: ((inout BoardData) -> Void)? = nil,
                   recording: VoiceRecording? = nil) async -> Bool {
        guard !busy, canWrite else { return false }
        busy = true
        defer { busy = false }
        let previous = data
        var affected: [BoardTask] = []
        do {
            for task in tasks {
                let old = previous.tasks.first { $0.id == task.id }
                if needsAlertUpdate(task, old: old) {
                    affected.append(task)
                    try await alerts.schedule(task)
                }
            }
            if change({ board in
                tasks.forEach { board.save($0) }
                move?(&board)
                if let recording { board.recordings.append(recording) }
            }) { return true }
        } catch {
            self.error = error.localizedDescription
        }
        for task in affected.reversed() {
            if let old = previous.tasks.first(where: { $0.id == task.id }),
               old.reminder.map({ $0 > .now || old.repeatInterval != .never }) == true {
                do { try await alerts.schedule(old) }
                catch { self.error = "Could not restore an alert. Review the task’s reminder in Gettly." }
            } else {
                try? alerts.cancel(task)
            }
        }
        return false
    }

    func delete(_ task: BoardTask) async {
        guard !busy, canWrite else { return }
        var removed = task
        removed.archived = true
        _ = await saveTasks([removed], moving: { board in
            board.tasks.removeAll { $0.id == task.id }
            for index in board.recordings.indices {
                board.recordings[index].taskIDs.removeAll { $0 == task.id }
            }
        })
    }

    func move(_ task: BoardTask, to column: BoardColumn, before target: UUID? = nil) async {
        guard task.id != target else { return }
        var changed = task
        changed.columnID = column.id
        if task.columnID != column.id {
            changed.completed = column.isCompletionColumn
            if task.completed && !changed.completed, changed.repeatInterval == .never,
               changed.reminder.map({ $0 <= .now }) == true {
                changed.reminder = nil
            }
        }
        _ = await saveTasks([changed], moving: { _ = $0.move(task.id, to: column.id, before: target) })
    }

    func toggle(_ task: BoardTask) async {
        var changed = task
        changed.completed.toggle()
        if changed.completed, let completed = data.columns.first(where: \.isCompletionColumn) {
            changed.columnID = completed.id
        } else if data.columns.first(where: { $0.id == changed.columnID })?.isCompletionColumn == true,
                  let active = data.columns.first(where: { !$0.isCompletionColumn }) {
            changed.columnID = active.id
        }
        if !changed.completed, changed.repeatInterval == .never, let date = changed.reminder, date <= .now {
            changed.reminder = nil
        }
        _ = await saveTasks([changed])
    }

    func saveNote(_ note: Note, recording: VoiceRecording? = nil) -> Bool {
        change { board in
            if let index = board.notes.firstIndex(where: { $0.id == note.id }) {
                board.notes[index] = note
            } else {
                board.notes.insert(note, at: 0)
            }
            if let recording { board.recordings.append(recording) }
        }
    }

    private func needsAlertUpdate(_ task: BoardTask, old: BoardTask?) -> Bool {
        guard task.reminder != nil || old?.reminder != nil else { return false }
        if task.completed || task.archived { return true }
        if task.repeatInterval == .never, let date = task.reminder, date <= .now,
           old?.reminder == date, old?.completed == false, old?.archived == false { return false }
        return old?.reminder != task.reminder || old?.title != task.title || old?.details != task.details ||
            old?.completed != task.completed || old?.archived != task.archived ||
            old?.repeatInterval != task.repeatInterval || old?.delivery != task.delivery
    }
}
