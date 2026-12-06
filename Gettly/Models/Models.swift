import Foundation

enum TaskColor: String, Codable, CaseIterable, Identifiable {
    case red, orange, yellow, green, blue, purple, pink, gray
    var id: Self { self }
}

enum Priority: String, Codable, CaseIterable, Identifiable {
    case low, normal, high
    var id: Self { self }
}

enum RepeatInterval: String, Codable, CaseIterable, Identifiable {
    case never, daily, weekly
    var id: Self { self }
    var component: Calendar.Component { self == .weekly ? .weekOfYear : .day }
}

struct BoardColumn: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var isCompletionColumn = false
}

struct Subtask: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var completed = false
}

struct BoardTask: Codable, Identifiable, Hashable {
    var id = UUID()
    var columnID: UUID
    var title = ""
    var details = ""
    var color: TaskColor = .purple
    var priority: Priority = .normal
    var category = ""
    var due: Date?
    var includesTime = false
    var reminder: Date?
    var delivery: String?
    var alertDelivery: AlertDelivery {
        get { delivery.flatMap(AlertDelivery.init(rawValue:)) ?? .notification }
        set { delivery = newValue.rawValue }
    }
    var repeatInterval: RepeatInterval = .never
    var completed = false
    var archived = false
    var subtasks: [Subtask] = []
    var created = Date()
    var modified = Date()
    var reminderID: String { "gettly.task." + id.uuidString }

    func isOverdue(at now: Date = .now, calendar: Calendar = .current) -> Bool {
        guard let due, !completed, !archived else { return false }
        if includesTime { return due < now }
        return due < calendar.startOfDay(for: now)
    }
}

struct Note: Codable, Identifiable, Hashable {
    var id = UUID()
    var title = ""
    var content = ""
    var category = ""
    var created = Date()
    var modified = Date()
    var displayTitle: String { title.isEmpty ? "Untitled note" : title }
}

struct VoiceRecording: Codable, Identifiable, Hashable {
    var id = UUID()
    var transcript: String
    var duration: TimeInterval
    var created = Date()
    var noteID: UUID?
    var taskIDs: [UUID] = []
    var audioFilename: String?
}

struct BoardData: Codable {
    var columns = [
        BoardColumn(name: "Inbox"), BoardColumn(name: "To Do"),
        BoardColumn(name: "In Progress"), BoardColumn(name: "Completed", isCompletionColumn: true)
    ]
    var tasks: [BoardTask] = []
    var notes: [Note] = []
    var recordings: [VoiceRecording] = []

    mutating func save(_ task: BoardTask) {
        var task = task
        task.modified = .now
        if let index = tasks.firstIndex(where: { $0.id == task.id }) {
            tasks[index] = task
        } else {
            tasks.append(task)
        }
    }

    @discardableResult
    mutating func move(_ id: UUID, to columnID: UUID, before targetID: UUID? = nil) -> Bool {
        guard let column = columns.first(where: { $0.id == columnID }),
              let index = tasks.firstIndex(where: { $0.id == id }), id != targetID else { return false }
        var task = tasks.remove(at: index)
        if task.columnID != columnID {
            task.completed = column.isCompletionColumn
        }
        task.columnID = columnID
        task.modified = .now
        let destination = tasks.firstIndex(where: { $0.id == targetID && $0.columnID == columnID })
        tasks.insert(task, at: destination ?? tasks.endIndex)
        return true
    }

    mutating func deleteColumn(_ id: UUID) {
        guard let fallback = columns.first(where: { $0.id != id && !$0.isCompletionColumn })
                ?? columns.first(where: { $0.id != id }) else { return }
        columns.removeAll { $0.id == id }
        for index in tasks.indices where tasks[index].columnID == id {
            tasks[index].columnID = fallback.id
        }
    }
}

struct BoardFile {
    let directory: URL
    var url: URL { directory.appendingPathComponent("board.json") }

    func load() throws -> BoardData {
        guard FileManager.default.fileExists(atPath: url.path) else { return BoardData() }
        return try JSONDecoder().decode(BoardData.self, from: Data(contentsOf: url))
    }

    func save(_ data: BoardData) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(data).write(to: url, options: .atomic)
    }
}

enum AlertDelivery: String, Codable, CaseIterable, Identifiable {
    case notification = "Reminder notification"
    case alarm = "Gettly system alarm"
    var id: Self { self }
}

struct ReminderPlan {
    var components: DateComponents
    var repeats: Bool

    static func make(for task: BoardTask, now: Date = .now, calendar: Calendar = .current) throws -> Self? {
        guard let reminder = task.reminder, !task.completed, !task.archived else { return nil }
        let units: Set<Calendar.Component>
        switch task.repeatInterval {
        case .never:
            guard reminder > now else { throw GettlyError.message("Choose a reminder time in the future.") }
            units = [.year, .month, .day, .hour, .minute, .second, .timeZone]
        case .daily:
            units = [.hour, .minute]
        case .weekly:
            units = [.weekday, .hour, .minute]
        }
        return Self(components: calendar.dateComponents(units, from: reminder),
                    repeats: task.repeatInterval != .never)
    }
}

enum GettlyError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self { case .message(let text): text }
    }
}
