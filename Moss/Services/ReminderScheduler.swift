import UserNotifications

/// Schedules the weekly walk reminder as a repeating local notification.
@MainActor
enum ReminderScheduler {
    private static let identifier = "weekly-walk-reminder"

    /// Applies `reminder`. Returns false when notifications are turned off for the app.
    static func apply(_ reminder: WalkReminder) async -> Bool {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        guard reminder.isOn else { return true }
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return false }

        let content = UNMutableNotificationContent()
        content.title = "Time for a walk?"
        content.body = "Pick a trail and see what you notice."
        content.sound = .default
        let when = DateComponents(hour: reminder.hour, minute: reminder.minute, weekday: reminder.weekday)
        let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: true)
        do {
            try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
            return true
        } catch {
            return false
        }
    }
}
