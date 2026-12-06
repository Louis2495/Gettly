import Foundation
import XCTest
@testable import GettlyCore

final class GettlyCoreTests: XCTestCase {
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return value
    }

    private var engine: VoiceCommands {
        VoiceCommands(calendar: calendar, now: date(4, 8), defaultHour: 10, defaultMinute: 30)
    }

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 5, day: day, hour: hour, minute: minute)) ?? .distantPast
    }

    func testRequiredVoiceCommands() throws {
        let alarm = try XCTUnwrap(engine.parse("Set an alarm for 6 AM that says wake up.").first)
        XCTAssertEqual(alarm.action, .alarm)
        XCTAssertEqual(alarm.title, "wake up")
        XCTAssertEqual(alarm.date, date(5, 6))

        let homework = try XCTUnwrap(engine.parse("Remind me tomorrow at 4 PM to submit my homework.").first)
        XCTAssertEqual(homework.action, .reminder)
        XCTAssertEqual(homework.title, "submit my homework")
        XCTAssertEqual(homework.date, date(5, 16))
        XCTAssertFalse(homework.needsReview)

        let project = try XCTUnwrap(engine.parse("Add finish my project to my to-do list.").first)
        XCTAssertEqual(project.action, .task)
        XCTAssertEqual(project.title, "finish my project")
        XCTAssertNil(project.date)

        let bills = try XCTUnwrap(engine.parse("Create a red high-priority task called pay bills due Friday.").first)
        XCTAssertEqual(bills.action, .task)
        XCTAssertEqual(bills.title, "pay bills")
        XCTAssertEqual(bills.color, .red)
        XCTAssertEqual(bills.priority, .high)
        XCTAssertEqual(bills.date, date(8, 10, 30))
        XCTAssertFalse(bills.hasTime)

        let workout = try XCTUnwrap(engine.parse("Move my workout task to In Progress.").first)
        XCTAssertEqual(workout.action, .move)
        XCTAssertEqual(workout.title, "workout")
        XCTAssertEqual(workout.column, "In Progress")
        XCTAssertTrue(workout.needsReview)

        let oven = try XCTUnwrap(engine.parse("Remind me in two hours to check the oven.").first)
        XCTAssertEqual(oven.action, .reminder)
        XCTAssertEqual(oven.title, "check the oven")
        XCTAssertEqual(oven.date, date(4, 10))
    }

    func testAmbiguousAndDefaultTimes() throws {
        let ambiguous = try XCTUnwrap(engine.parse("Remind me tomorrow at 4 to call.").first)
        XCTAssertTrue(ambiguous.needsReview)
        XCTAssertTrue(engine.parse("Remind me tomorrow at 4 PM or 5 PM to call.").first?.needsReview == true)
        let dateOnly = try XCTUnwrap(engine.parse("Remind me to call tomorrow.").first)
        XCTAssertEqual(dateOnly.title, "call")
        XCTAssertEqual(dateOnly.date, date(5, 10, 30))
        XCTAssertTrue(dateOnly.needsReview)
        let tonight = try XCTUnwrap(engine.parse("Remind me to take the trash out tonight at 8.").first)
        XCTAssertEqual(tonight.date, date(4, 20))
        let rent = try XCTUnwrap(engine.parse("Schedule a reminder to pay rent on the first of next month.").first)
        XCTAssertEqual(rent.title, "pay rent")
        XCTAssertEqual(calendar.component(.month, from: try XCTUnwrap(rent.date)), 6)
        XCTAssertTrue(rent.needsReview)
    }

    func testComplexCaptureRequiresConfirmation() {
        let commands = engine.parse("I need to finish my presentation, call Sarah tomorrow, and remember to pick up groceries on Friday.")
        XCTAssertEqual(commands.map(\.title), ["finish my presentation", "call Sarah", "pick up groceries"])
        XCTAssertTrue(commands.allSatisfy(\.needsReview))
        XCTAssertEqual(engine.parse("A thought after my walk").first?.action, .note)
        XCTAssertEqual(engine.parse("Mark grocery shopping as completed.").first?.title, "grocery shopping")
        XCTAssertEqual(engine.parse("Reschedule workout to tomorrow at 2 PM").first?.date, date(5, 14))
    }

    func testBoardMovesReorderingAndDeletion() throws {
        var board = BoardData()
        let inbox = try XCTUnwrap(board.columns.first)
        let done = try XCTUnwrap(board.columns.last)
        let draft = BoardTask(columnID: inbox.id, title: "Draft")
        let review = BoardTask(columnID: inbox.id, title: "Review")
        board.save(draft)
        board.save(review)
        XCTAssertTrue(board.move(review.id, to: inbox.id, before: draft.id))
        XCTAssertEqual(board.tasks.map(\.id), [review.id, draft.id])
        XCTAssertTrue(board.move(draft.id, to: done.id))
        XCTAssertEqual(board.tasks.last?.completed, true)
        board.deleteColumn(done.id)
        XCTAssertEqual(board.tasks.last?.columnID, inbox.id)
        XCTAssertTrue(board.tasks.last?.completed == true)
        XCTAssertFalse(board.move(draft.id, to: inbox.id, before: draft.id))
    }

    func testDateWithoutTimeDoesNotBecomeOverdueUntilNextDay() {
        var task = BoardTask(columnID: UUID(), title: "Due today", due: date(4, 0))
        XCTAssertFalse(task.isOverdue(at: date(4, 12), calendar: calendar))
        XCTAssertTrue(task.isOverdue(at: date(5, 0), calendar: calendar))
        task.includesTime = true
        XCTAssertTrue(task.isOverdue(at: date(4, 12), calendar: calendar))
        task.completed = true
        XCTAssertFalse(task.isOverdue(at: date(4, 12), calendar: calendar))
    }

    func testTaskNoteAndRecordingPersistAcrossReload() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = BoardFile(directory: root)
        var board = try file.load()
        let inbox = try XCTUnwrap(board.columns.first)
        let task = BoardTask(columnID: inbox.id, title: "Take notes", color: .blue, reminder: date(5, 16))
        let note = Note(title: "Ideas", content: "First idea")
        let recording = VoiceRecording(transcript: "First idea", duration: 3, noteID: note.id, taskIDs: [task.id])
        board.save(task)
        board.notes = [note]
        board.recordings = [recording]
        try file.save(board)

        let reopened = try BoardFile(directory: root).load()
        XCTAssertEqual(reopened.columns, board.columns)
        XCTAssertEqual(reopened.tasks, board.tasks)
        XCTAssertEqual(reopened.tasks.first?.reminderID, task.reminderID)
        XCTAssertEqual(reopened.notes, [note])
        XCTAssertEqual(reopened.recordings, [recording])
    }

    func testReminderPlanHandlesScheduleRescheduleAndCancellation() throws {
        var task = BoardTask(columnID: UUID(), title: "Call", reminder: date(5, 16))
        let original = try XCTUnwrap(ReminderPlan.make(for: task, now: date(4, 8), calendar: calendar))
        XCTAssertFalse(original.repeats)
        XCTAssertEqual(original.components.day, 5)
        XCTAssertEqual(original.components.hour, 16)

        let identifier = task.reminderID
        task.reminder = date(6, 17)
        task.repeatInterval = .weekly
        let updated = try XCTUnwrap(ReminderPlan.make(for: task, now: date(4, 8), calendar: calendar))
        XCTAssertTrue(updated.repeats)
        XCTAssertEqual(updated.components.weekday, 4)
        XCTAssertEqual(updated.components.hour, 17)
        XCTAssertNil(updated.components.day)
        XCTAssertEqual(task.reminderID, identifier)
        task.archived = true
        XCTAssertNil(try ReminderPlan.make(for: task, now: date(4, 8), calendar: calendar))
        task.archived = false
        task.repeatInterval = .never
        XCTAssertThrowsError(try ReminderPlan.make(for: task, now: date(7, 8), calendar: calendar))
    }

    func testUnreadableDataIsNotSilentlyReplaced() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = BoardFile(directory: root)
        try file.save(BoardData())
        let corrupt = Data("malformed".utf8)
        try corrupt.write(to: file.url)
        XCTAssertThrowsError(try file.load())
        XCTAssertEqual(try Data(contentsOf: file.url), corrupt)
    }
}
