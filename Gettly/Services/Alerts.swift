import Foundation
import SwiftUI
import UserNotifications
#if canImport(AlarmKit)
import AlarmKit

@available(iOS 26.0, *)
private struct GettlyAlarmMetadata: AlarmMetadata {}
#endif

@MainActor
struct Alerts {
    static var supportsAlarms: Bool {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) { return true }
        #endif
        return false
    }

    private let center = UNUserNotificationCenter.current()

    func schedule(_ task: BoardTask, calendar: Calendar = .current) async throws {
        if task.alertDelivery == .alarm, task.reminder != nil, !task.archived, !task.completed {
            #if canImport(AlarmKit)
            if #available(iOS 26.0, *), let date = task.reminder {
                guard date > .now else { throw GettlyError.message("Choose an alarm time in the future.") }
                guard try await AlarmManager.shared.requestAuthorization() == .authorized else {
                    throw GettlyError.message("Allow Gettly alarms in iOS Settings, or choose a reminder notification.")
                }
                let stop = AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.fill")
                let presentation = AlarmPresentation(alert: .init(title: LocalizedStringResource(stringLiteral: task.title), stopButton: stop))
                let attributes = AlarmAttributes(presentation: presentation, metadata: GettlyAlarmMetadata(), tintColor: .indigo)
                let configuration = AlarmManager.AlarmConfiguration.alarm(schedule: .fixed(date), attributes: attributes)
                try cancelSystemAlarm(task.id)
                _ = try await AlarmManager.shared.schedule(id: task.id, configuration: configuration)
                center.removePendingNotificationRequests(withIdentifiers: [task.reminderID])
                return
            }
            #endif
            throw GettlyError.message("System alarms require iOS 26 and an AlarmKit build. Choose a reminder notification.")
        }
        guard let trigger = try notificationTrigger(task, calendar: calendar) else {
            try cancel(task)
            return
        }
        guard try await center.requestAuthorization(options: [.alert, .sound, .badge]) else {
            throw GettlyError.message("Allow Gettly notifications in iOS Settings to schedule this reminder.")
        }
        let content = UNMutableNotificationContent()
        content.title = task.title
        content.body = task.details.isEmpty ? "Scheduled reminder from Gettly" : task.details
        content.sound = .default
        try await center.add(UNNotificationRequest(identifier: task.reminderID, content: content, trigger: trigger))
        try cancelSystemAlarm(task.id)
    }

    func notificationTrigger(_ task: BoardTask, now: Date = .now, calendar: Calendar = .current) throws -> UNCalendarNotificationTrigger? {
        guard let plan = try ReminderPlan.make(for: task, now: now, calendar: calendar) else { return nil }
        return UNCalendarNotificationTrigger(dateMatching: plan.components, repeats: plan.repeats)
    }

    func cancel(_ task: BoardTask) throws {
        try cancelSystemAlarm(task.id)
        center.removePendingNotificationRequests(withIdentifiers: [task.reminderID])
        center.removeDeliveredNotifications(withIdentifiers: [task.reminderID])
    }

    private func cancelSystemAlarm(_ id: UUID) throws {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *), (try? AlarmManager.shared.alarms)?.contains(where: { $0.id == id }) == true {
            try AlarmManager.shared.cancel(id: id)
        }
        #endif
    }
}
