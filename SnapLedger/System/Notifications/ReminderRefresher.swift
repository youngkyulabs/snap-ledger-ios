import Foundation
import SwiftData

/// Reschedules reminder notifications based on current settings and pending count.
@MainActor
enum ReminderRefresher {
    static func refresh(in context: ModelContext) async {
        let scheduler = NotificationScheduler()
        guard let settings = try? context.fetch(FetchDescriptor<AppSettings>()).first,
              settings.reminderEnabled else {
            scheduler.clear()
            return
        }
        // A failed read keeps the scheduled reminder.
        guard let pendingCount = try? ReviewQueue.count(in: context) else { return }
        await scheduler.refresh(
            hour: settings.reminderHour,
            minute: settings.reminderMinute,
            pendingCount: pendingCount
        )
    }

    /// Also updates the app icon badge, for work done while no screen is up to do it.
    static func refreshWithBadge(in context: ModelContext) async {
        if let count = try? ReviewQueue.count(in: context) {
            await NotificationScheduler().syncIconBadge(count: count)
        }
        await refresh(in: context)
    }
}
