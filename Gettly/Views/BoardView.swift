import SwiftUI
import UIKit

struct BoardView: View {
    enum Period: String, CaseIterable, Identifiable {
        case board = "All", today = "Today", tomorrow = "Tomorrow", week = "This week"
        case overdue = "Overdue", reminders = "Reminders", completed = "Done", archive = "Archive"
        var id: Self { self }

        func includes(_ task: BoardTask, now: Date = .now, calendar: Calendar = .current) -> Bool {
            if self == .archive { return task.archived }
            guard !task.archived else { return false }
            switch self {
            case .board: return true
            case .archive: return false
            case .completed: return task.completed
            case .overdue: return task.isOverdue(at: now, calendar: calendar)
            case .reminders: return !task.completed && (task.reminder.map { $0 >= now || task.repeatInterval != .never } ?? false)
            case .today: return task.due.map { calendar.isDate($0, inSameDayAs: now) } ?? false
            case .tomorrow:
                guard let due = task.due, let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) else { return false }
                return calendar.isDate(due, inSameDayAs: tomorrow)
            case .week: return task.due.map { calendar.isDate($0, equalTo: now, toGranularity: .weekOfYear) } ?? false
            }
        }
    }

    @EnvironmentObject private var store: BoardStore
    @AppStorage("taskColor") private var defaultColor = TaskColor.purple.rawValue
    @AppStorage("haptics") private var haptics = true
    @State private var period: Period = .board
    @State private var query = ""
    @State private var color: TaskColor?
    @State private var priority: Priority?
    @State private var dueFirst = false
    @State private var editor: BoardTask?
    @State private var showColumns = false
    @State private var deleteTask: BoardTask?
    @State private var undo: BoardTask?

    private var visible: [BoardTask] {
        let results = store.data.tasks.filter { task in
            period.includes(task) && (color == nil || color == task.color) &&
            (priority == nil || priority == task.priority) &&
            (query.isEmpty || [task.title, task.details, task.category].contains { $0.localizedCaseInsensitiveContains(query) })
        }
        return dueFirst ? results.sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) } : results
    }

    private var canReorder: Bool { !dueFirst && period == .board && query.isEmpty && color == nil && priority == nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header.padding(.horizontal, 20)
                    overview.padding(.horizontal, 20)
                    filters
                    if period == .board {
                        board
                    } else if visible.isEmpty {
                        EmptyMessage(title: "Nothing here yet", detail: "Tasks matching this view will appear here.", icon: "tray")
                    } else {
                        LazyVStack(spacing: 10) {
                            ForEach(visible) { card($0) }
                        }
                        .padding(.horizontal, 20)
                    }
                }
                .padding(.vertical, 16)
            }
            .background(Palette.canvas)
            .navigationTitle("Gettly")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "Search tasks")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Manage columns", systemImage: "rectangle.split.3x1") { showColumns = true }
                        Menu("Color", systemImage: "paintpalette") {
                            Picker("Color", selection: $color) {
                                Text("All colors").tag(nil as TaskColor?)
                                ForEach(TaskColor.allCases) { Text($0.rawValue.capitalized).tag(Optional($0)) }
                            }
                        }
                        Menu("Priority", systemImage: "flag") {
                            Picker("Priority", selection: $priority) {
                                Text("All priorities").tag(nil as Priority?)
                                ForEach(Priority.allCases) { Text($0.rawValue.capitalized).tag(Optional($0)) }
                            }
                        }
                        Toggle("Sort by due date", isOn: $dueFirst)
                        if let undo {
                            Button("Undo completion", systemImage: "arrow.uturn.backward") {
                                Task {
                                    if await store.saveTasks([undo]) { self.undo = nil }
                                }
                            }
                        }
                    } label: { Label("Board options", systemImage: "ellipsis.circle") }
                }
            }
            .sheet(item: $editor) { task in
                TaskEditor(task: task).environmentObject(store)
            }
            .sheet(isPresented: $showColumns) { ColumnEditor().environmentObject(store) }
            .confirmationDialog("Delete this task?", isPresented: Binding(get: { deleteTask != nil },
                set: { if !$0 { deleteTask = nil } }), titleVisibility: .visible, presenting: deleteTask) { task in
                Button("Delete task", role: .destructive) { Task { await store.delete(task) } }
            }
            .modifier(StoreError())
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(Date.now.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                .font(.subheadline.weight(.medium)).foregroundStyle(Palette.accent)
            Text(greeting).font(Palette.display(.largeTitle)).accessibilityAddTraits(.isHeader)
            Text("Give your day a little direction.").font(.subheadline).foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Button { addTask() } label: {
                    Label("New task", systemImage: "plus").font(.headline)
                        .padding(.horizontal, 10).frame(minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                CaptureButton()
            }
            .padding(.top, 4)
        }
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: .now)
        if hour < 12 { return "Good morning" }
        if hour < 18 { return "Good afternoon" }
        return "Good evening"
    }

    private var overview: some View {
        let active = store.data.tasks.filter { !$0.archived }
        let today = active.filter { Period.today.includes($0) && !$0.completed }.count
        let late = active.filter { $0.isOverdue() }.count
        let completed = active.filter(\.completed).count
        return VStack(alignment: .leading, spacing: 10) {
            Text("At a glance").font(.headline).accessibilityAddTraits(.isHeader)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 18) { summary(today, late, completed) }
                VStack(alignment: .leading, spacing: 8) { summary(today, late, completed) }
            }
            ProgressView(value: Double(completed), total: Double(max(active.count, 1)))
                .tint(Palette.accent).accessibilityLabel("Completion progress")
                .accessibilityValue("\(completed) of \(active.count) tasks")
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 20))
    }

    @ViewBuilder private func summary(_ today: Int, _ late: Int, _ completed: Int) -> some View {
        Button("\(today) today") { period = .today }
        Button("\(late) overdue") { period = .overdue }
        Button("\(completed) done") { period = .completed }
    }

    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Period.allCases) { option in
                    Button { period = option } label: {
                        Text(option.rawValue).font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).frame(minHeight: 44)
                            .background(period == option ? Palette.accent.opacity(0.14) : Palette.surface, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(period == option ? .isSelected : [])
                }
            }
            .padding(.horizontal, 20)
        }
    }

    private var board: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 14) {
                ForEach(store.data.columns) { column in
                    let tasks = visible.filter { $0.columnID == column.id }
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(column.name).font(.headline).accessibilityAddTraits(.isHeader)
                            Text(tasks.count.formatted()).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            Spacer()
                            Button { addTask(column) } label: {
                                Image(systemName: "plus").frame(width: 44, height: 44)
                            }
                            .accessibilityLabel("Add task to \(column.name)")
                        }
                        if tasks.isEmpty {
                            EmptyMessage(title: "Room to breathe", detail: "Add a task or move one here.", icon: "tray")
                        }
                        ForEach(tasks) { task in
                            if canReorder {
                                card(task).draggable(task.id.uuidString).dropDestination(for: String.self) { items, _ in
                                    drop(items, column: column, before: task.id)
                                }
                            } else { card(task) }
                        }
                        if !tasks.isEmpty && canReorder {
                            Text("Drop at end").font(.caption).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(Palette.accent.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                                .dropDestination(for: String.self) { items, _ in drop(items, column: column) }
                        }
                    }
                    .padding(12).containerRelativeFrame(.horizontal) { length, _ in min(length * 0.80, 360) }
                    .background(Palette.accent.opacity(0.055), in: RoundedRectangle(cornerRadius: 20))
                    .dropDestination(for: String.self) { items, _ in
                        guard canReorder, tasks.isEmpty else { return false }
                        return drop(items, column: column)
                    }
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal, 20)
        }
        .scrollTargetBehavior(.viewAligned)
    }

    private func card(_ task: BoardTask) -> some View {
        TaskCard(task: task, edit: { editor = task }, toggle: {
            Task {
                let willComplete = !task.completed
                await store.toggle(task)
                if store.data.tasks.first(where: { $0.id == task.id })?.completed == willComplete {
                    undo = task
                    if haptics { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
                }
            }
        })
        .contextMenu {
            Menu("Move to", systemImage: "arrow.right") {
                ForEach(store.data.columns) { column in
                    Button(column.name) { Task { await store.move(task, to: column) } }
                }
            }
            Button("Duplicate", systemImage: "plus.square.on.square") {
                var copy = task
                copy.id = UUID()
                copy.created = .now
                copy.reminder = nil
                editor = copy
            }
            Button(task.archived ? "Restore to board" : "Archive", systemImage: "archivebox") {
                Task {
                    var changed = task
                    changed.archived.toggle()
                    if !changed.archived, changed.repeatInterval == .never, changed.reminder.map({ $0 <= .now }) == true {
                        changed.reminder = nil
                    }
                    _ = await store.saveTasks([changed])
                }
            }
            Button("Delete", systemImage: "trash", role: .destructive) { deleteTask = task }
        }
        .accessibilityAction(named: "Edit task") { editor = task }
        .disabled(store.busy)
    }

    private func addTask(_ column: BoardColumn? = nil) {
        guard let target = column ?? store.data.columns.first else { return }
        editor = BoardTask(columnID: target.id, color: TaskColor(rawValue: defaultColor) ?? .purple,
                           completed: target.isCompletionColumn)
    }

    private func drop(_ items: [String], column: BoardColumn, before target: UUID? = nil) -> Bool {
        guard !store.busy, let value = items.first, let id = UUID(uuidString: value), id != target,
              let task = store.data.tasks.first(where: { $0.id == id && !$0.archived }) else { return false }
        Task { await store.move(task, to: column, before: target) }
        return true
    }
}

private struct TaskCard: View {
    let task: BoardTask
    let edit: () -> Void
    let toggle: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Button(action: toggle) {
                Image(systemName: task.completed ? "checkmark.circle.fill" : "circle")
                    .font(.title3.weight(.medium)).foregroundStyle(task.completed ? Palette.accent : .secondary)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(task.completed ? "Reopen task" : "Complete task")
            Button(action: edit) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(task.title).font(.headline).strikethrough(task.completed).foregroundStyle(.primary)
                    if !task.details.isEmpty {
                        Text(task.details).lineLimit(2).foregroundStyle(.secondary)
                    }
                    if let due = task.due {
                        Label(task.includesTime ? due.formatted(date: .abbreviated, time: .shortened)
                              : due.formatted(date: .abbreviated, time: .omitted), systemImage: "calendar")
                            .foregroundStyle(task.isOverdue() ? Color.red : Color.secondary)
                    }
                    if task.reminder != nil {
                        Label(task.alertDelivery == .alarm ? "System alarm" : "Reminder", systemImage: "bell")
                            .foregroundStyle(.secondary)
                    }
                    if !task.category.isEmpty {
                        Label(task.category, systemImage: "tag").foregroundStyle(.secondary)
                    }
                    if task.priority != .normal {
                        Label(task.priority.rawValue.capitalized + " priority", systemImage: "flag")
                            .foregroundStyle(.secondary)
                    }
                    if !task.subtasks.isEmpty {
                        Text("\(task.subtasks.filter(\.completed).count)/\(task.subtasks.count) subtasks")
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.caption)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 12).padding(.trailing, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 15))
        .overlay(alignment: .leading) {
            Capsule().fill(task.color.tint).frame(width: 3).padding(.vertical, 9).accessibilityHidden(true)
        }
        .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(Palette.line).allowsHitTesting(false))
    }
}
