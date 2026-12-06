import Foundation

enum VoiceAction: String {
    case note = "Save note", task = "Create task", reminder = "Schedule reminder"
    case alarm = "Schedule alarm", move = "Move task", complete = "Complete task"
    case update = "Update task"
}

struct VoiceCommand: Identifiable {
    let id = UUID()
    var action: VoiceAction
    var title: String
    var date: Date?
    var hasTime = false
    var color: TaskColor?
    var priority: Priority?
    var column: String?
    var needsReview = false
}

struct VoiceCommands {
    var calendar = Calendar.current
    var now = Date.now
    var defaultHour = 9
    var defaultMinute = 0

    func parse(_ transcript: String) -> [VoiceCommand] {
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        if text.match(#"^(i need to|i have to) "#) != nil {
            let list = text.removing(#"^(i need to|i have to) "#)
                .replacing(#",? and (?:remember to |then )?"#, with: ",")
                .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            if list.count > 1 {
                return list.map {
                    var command = parseOne("create a task to " + $0)
                    command.needsReview = true
                    return command
                }
            }
        }
        return [parseOne(text)]
    }

    private func parseOne(_ text: String) -> VoiceCommand {
        if let groups = text.match(#"^move (.+?) to (.+?)[.!]?$"#) {
            return VoiceCommand(action: .move, title: groups[1].removing(#"^my | task$"#), column: groups[2], needsReview: true)
        }
        if let groups = text.match(#"^mark (.+?) (?:as )?(?:completed|complete|done)[.!]?$"#) {
            return VoiceCommand(action: .complete, title: groups[1].removing(#"^my | task$"#), needsReview: true)
        }
        if let groups = text.match(#"^(?:update|reschedule) (.+?)(?: to | due )(.+)$"#) {
            let schedule = parseDate(groups[2])
            return VoiceCommand(action: .update, title: groups[1].removing(#"^my | task$"#),
                                date: schedule.date, hasTime: schedule.time, needsReview: true)
        }
        let action: VoiceAction
        var body = text
        if text.match(#"^(?:set|create) (?:an? )?alarm\b"#) != nil {
            action = .alarm
            body = text.removing(#"^(?:set|create) (?:an? )?alarm\s*(?:for )?"#)
        } else if text.match(#"^(?:remind me\b|(?:schedule|set|create) (?:a )?reminder\b)"#) != nil {
            action = .reminder
            body = text.removing(#"^(?:remind me|(?:schedule|set|create) (?:a )?reminder)\s*"#)
        } else if text.match(#"^(?:create|add|make)\b"#) != nil {
            action = .task
            body = text.removing(#"^(?:create|add|make)\s+(?:an?\s+)?"#)
        } else {
            return VoiceCommand(action: .note, title: text)
        }

        var color: TaskColor?
        var priority: Priority?
        if action == .task, let groups = body.match(#"^((?:(?:red|orange|yellow|green|blue|purple|pink|gray|(?:low|normal|high)[- ]priority)\s+)*)task\b\s*(?:called |to )?"#) {
            color = TaskColor.allCases.first { groups[1].match("\\b" + $0.rawValue + "\\b") != nil }
            priority = Priority.allCases.first { groups[1].match("\\b" + $0.rawValue + "[- ]priority") != nil }
            body = String(body.dropFirst(groups[0].count))
        }
        let schedule = parseDate(body)
        var title = body
        for phrase in schedule.phrases { title = title.replacingOccurrences(of: phrase, with: " ", options: .caseInsensitive) }
        title = title.replacing(#"\s+"#, with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .removing(#"[.!?]+$"#)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .removing(#"^(?:to |about |that says )|(?:\s+(?:by|due|on|at|for))+$|\s+to (?:my )?to[- ]?do list$"#)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty && action == .alarm { title = "Alarm" }
        let requiresTime = action == .reminder || action == .alarm
        let uncertainty = text.match(#"\b(?:or|maybe|approximately|around|sometime)\b"#) != nil
        let needsReview = title.isEmpty || schedule.ambiguous || uncertainty ||
            (requiresTime && (schedule.date == nil || !schedule.time || (schedule.date ?? now) <= now))
        return VoiceCommand(action: action, title: title, date: schedule.date, hasTime: schedule.time,
                            color: color, priority: priority, needsReview: needsReview)
    }

    private func parseDate(_ text: String) -> (date: Date?, time: Bool, phrases: [String], ambiguous: Bool) {
        let start = calendar.startOfDay(for: now)
        let words = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5,
                     "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10]
        if let match = text.match(#"\bin (\d+|one|two|three|four|five|six|seven|eight|nine|ten) (minutes?|hours?|days?|weeks?)\b"#),
           let amount = Int(match[1]) ?? words[match[1].lowercased()] {
            let unit = match[2].lowercased()
            let component: Calendar.Component = unit.hasPrefix("minute") ? .minute
                : unit.hasPrefix("hour") ? .hour : unit.hasPrefix("week") ? .weekOfYear : .day
            return (calendar.date(byAdding: component, value: amount, to: now), true, [match[0]], amount <= 0)
        }
        var day: Date?
        var phrases: [String] = []
        var tonight = false
        if let match = text.match(#"\b(?:on )?(?:the )?(?:first|1st) of next month\b"#),
           let month = calendar.dateInterval(of: .month, for: now) {
            day = month.end
            phrases.append(match[0])
        } else if let match = text.match(#"\b(?:today|tomorrow|tonight)\b"#) {
            let word = match[0].lowercased()
            tonight = word == "tonight"
            day = calendar.date(byAdding: .day, value: word == "tomorrow" ? 1 : 0, to: start)
            phrases.append(match[0])
        } else if let match = text.match(#"\b(next )?(sunday|monday|tuesday|wednesday|thursday|friday|saturday)\b"#) {
            let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
            if let weekday = weekdays.firstIndex(of: match[2].lowercased()) {
                var offset = (weekday + 1 - calendar.component(.weekday, from: start) + 7) % 7
                if offset == 0 { offset = 7 }
                if !match[1].isEmpty, offset < 7 { offset += 7 }
                day = calendar.date(byAdding: .day, value: offset, to: start)
                phrases.append(match[0])
            }
        }
        if let match = text.match(#"\b(?:at\s+)?(\d{1,2})(?::(\d{2}))?\s*(a\.?m\.?|p\.?m\.?)\b|\bat\s+(\d{1,2})(?::(\d{2}))?\b"#) {
            var ambiguous = false
            var hour = Int(match[1].isEmpty ? match[4] : match[1]) ?? -1
            let minute = Int(match[2].isEmpty ? match[5] : match[2]) ?? 0
            let suffix = match[3].lowercased()
            if !suffix.isEmpty {
                guard (1...12).contains(hour), (0...59).contains(minute) else { return (nil, false, [], true) }
                hour = hour % 12 + (suffix.hasPrefix("p") ? 12 : 0)
            } else if (1...12).contains(hour) {
                if tonight { hour = hour % 12 + 12 } else { ambiguous = true }
            }
            guard (0...23).contains(hour), (0...59).contains(minute) else { return (nil, false, [], true) }
            var date = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day ?? start)
            if day == nil, let value = date, value <= now,
               let tomorrow = calendar.date(byAdding: .day, value: 1, to: start) {
                date = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: tomorrow)
            }
            return (date, true, phrases + [match[0]], ambiguous)
        }
        #if canImport(Darwin)
        if day == nil, let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue),
           let match = detector.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let range = Range(match.range, in: text), let date = match.date {
            return (date, false, [String(text[range])], true)
        }
        #endif
        let date = day.flatMap { calendar.date(bySettingHour: defaultHour, minute: defaultMinute, second: 0, of: $0) }
        return (date, false, phrases, false)
    }
}

private extension String {
    func match(_ pattern: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let result = regex.firstMatch(in: self, range: NSRange(startIndex..., in: self)) else { return nil }
        return (0..<result.numberOfRanges).map { index in
            Range(result.range(at: index), in: self).map { String(self[$0]) } ?? ""
        }
    }

    func replacing(_ pattern: String, with value: String) -> String {
        replacingOccurrences(of: "(?i)" + pattern, with: value, options: .regularExpression)
    }

    func removing(_ pattern: String) -> String { replacing(pattern, with: "") }
}
