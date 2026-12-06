import SwiftUI

struct TaskEditor: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: BoardStore
    @AppStorage("defaultReminderMinutes") private var defaultMinutes = 9 * 60
    @State private var task: BoardTask
    @State private var subtask = ""
    private let original: BoardTask

    init(task: BoardTask) {
        original = task
        _task = State(initialValue: task)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Task") {
                    TextField("Title", text: $task.title)
                    TextField("Details", text: $task.details, axis: .vertical).lineLimit(2...6)
                    TextField("Category", text: $task.category)
                    Picker("Column", selection: $task.columnID) {
                        ForEach(store.data.columns) { Text($0.name).tag($0.id) }
                    }
                    Picker("Priority", selection: $task.priority) {
                        ForEach(Priority.allCases) { Text($0.rawValue.capitalized).tag($0) }
                    }
                    Picker("Color", selection: $task.color) {
                        ForEach(TaskColor.allCases) {
                            Label($0.rawValue.capitalized, systemImage: "circle.fill").foregroundStyle($0.tint).tag($0)
                        }
                    }
                    Toggle("Completed", isOn: $task.completed)
                }
                Section("Schedule") {
                    Toggle("Due date", isOn: Binding(get: { task.due != nil }, set: { task.due = $0 ? .now : nil }))
                    if task.due != nil {
                        DatePicker("Due", selection: Binding(get: { task.due ?? .now }, set: { task.due = $0 }),
                                   displayedComponents: task.includesTime ? [.date, .hourAndMinute] : [.date])
                        Toggle("Include time", isOn: $task.includesTime)
                    }
                    Toggle("Schedule alert", isOn: Binding(get: { task.reminder != nil }, set: {
                        task.reminder = $0 ? suggestedReminder : nil
                    }))
                    if task.reminder != nil {
                        if Alerts.supportsAlarms {
                            Picker("Delivery", selection: $task.alertDelivery) {
                                ForEach(AlertDelivery.allCases) { Text($0.rawValue).tag($0) }
                            }
                        } else {
                            LabeledContent("Delivery", value: "Reminder notification")
                        }
                        DatePicker("Alert time", selection: Binding(get: { task.reminder ?? suggestedReminder },
                                                                  set: { task.reminder = $0 }))
                        if task.alertDelivery == .notification {
                            Picker("Repeat reminder", selection: $task.repeatInterval) {
                                ForEach(RepeatInterval.allCases) { Text($0.rawValue.capitalized).tag($0) }
                            }
                            if task.repeatInterval != .never {
                                Text("Repeats from the next matching day and time.").font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        if task.completed || task.archived {
                            Text("Completed and archived tasks do not send alerts.").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                Section("Subtasks") {
                    ForEach($task.subtasks) { $item in Toggle(item.title, isOn: $item.completed) }
                        .onDelete { task.subtasks.remove(atOffsets: $0) }
                    HStack {
                        TextField("New subtask", text: $subtask).onSubmit(addSubtask)
                        Button("Add", action: addSubtask).disabled(subtask.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                if store.data.tasks.contains(where: { $0.id == task.id }) {
                    LabeledContent("Created", value: task.created.formatted(date: .abbreviated, time: .shortened))
                }
            }
            .navigationTitle(store.data.tasks.contains { $0.id == task.id } ? "Edit task" : "New task")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(store.busy || task.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .interactiveDismissDisabled(store.busy)
            .modifier(StoreError())
        }
    }

    private var suggestedReminder: Date {
        let calendar = Calendar.current
        let day = task.due ?? .now
        if task.includesTime, day > .now { return day }
        let date = calendar.date(bySettingHour: defaultMinutes / 60, minute: defaultMinutes % 60, second: 0, of: day)
        if let date, date > .now { return date }
        return Date.now.addingTimeInterval(3600)
    }

    private func addSubtask() {
        let title = subtask.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        task.subtasks.append(Subtask(title: title))
        subtask = ""
    }

    private func save() {
        var updated = task
        updated.title = task.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if task.columnID != original.columnID,
           let column = store.data.columns.first(where: { $0.id == updated.columnID }) {
            updated.completed = column.isCompletionColumn
        } else if task.completed != original.completed {
            if updated.completed, let column = store.data.columns.first(where: \.isCompletionColumn) {
                updated.columnID = column.id
            } else if store.data.columns.first(where: { $0.id == updated.columnID })?.isCompletionColumn == true,
                      let column = store.data.columns.first(where: { !$0.isCompletionColumn }) {
                updated.columnID = column.id
            }
        }
        if updated.alertDelivery == .alarm { updated.repeatInterval = .never }
        Task { if await store.saveTasks([updated]) { dismiss() } }
    }
}

struct ColumnEditor: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: BoardStore
    @State private var name = ""
    @State private var pendingDeletion: BoardColumn?
    @State private var renaming: BoardColumn?
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                Section("Board columns") {
                    ForEach(store.data.columns) { column in
                        Button {
                            newName = column.name
                            renaming = column
                        } label: {
                            HStack {
                                Text(column.name).foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: "pencil").foregroundStyle(Palette.accent)
                            }
                        }
                        .accessibilityLabel("Rename \(column.name)")
                    }
                    .onMove { source, destination in
                        store.change { $0.columns.move(fromOffsets: source, toOffset: destination) }
                    }
                    .onDelete { offsets in
                        guard store.data.columns.count > 1, let i = offsets.first else { return }
                        pendingDeletion = store.data.columns[i]
                    }
                }
                Section("Add column") {
                    TextField("Name", text: $name).onSubmit(add)
                    Button("Add column", action: add).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .navigationTitle("Columns")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .confirmationDialog("Delete column and move its tasks?", isPresented: Binding(get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }), titleVisibility: .visible, presenting: pendingDeletion) { column in
                Button("Delete \(column.name)", role: .destructive) {
                    store.change { $0.deleteColumn(column.id) }
                }
            }
            .alert("Rename column", isPresented: Binding(get: { renaming != nil },
                set: { if !$0 { renaming = nil } }), presenting: renaming) { column in
                TextField("Name", text: $newName)
                Button("Cancel", role: .cancel) {}
                Button("Save") {
                    let title = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard validName(title, excluding: column.id) else { return }
                    store.change { data in
                        guard let index = data.columns.firstIndex(where: { $0.id == column.id }) else { return }
                        data.columns[index].name = title
                    }
                }
            }
            .modifier(StoreError())
        }
    }

    private func validName(_ title: String, excluding id: UUID? = nil) -> Bool {
        guard !title.isEmpty else { return false }
        guard !store.data.columns.contains(where: {
            $0.id != id && $0.name.caseInsensitiveCompare(title) == .orderedSame
        }) else {
            store.error = "A column with this name already exists."
            return false
        }
        return true
    }

    private func add() {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard validName(title) else { return }
        if store.change({ $0.columns.append(BoardColumn(name: title)) }) { name = "" }
    }
}
