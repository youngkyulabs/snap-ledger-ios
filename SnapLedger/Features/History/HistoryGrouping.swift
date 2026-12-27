import Foundation

enum HistoryGrouping {
    struct DayGroup: Identifiable {
        let id: DateComponents
        let title: String
        let entries: [SavedEntry]
    }

    struct MonthGroup: Identifiable {
        let id: DateComponents
        let days: [DayGroup]
    }

    static func group(
        entries: [SavedEntry],
        now: Date = .now,
        calendar: Calendar = .current,
        locale: Locale = Locale(identifier: "ko_KR")
    ) -> [MonthGroup] {
        guard !entries.isEmpty else { return [] }

        let dayFormatter = DateFormatter()
        dayFormatter.calendar = calendar
        dayFormatter.locale = locale
        dayFormatter.timeZone = calendar.timeZone
        let currentYear = calendar.component(.year, from: now)

        var buckets: [DateComponents: [SavedEntry]] = [:]
        for entry in entries {
            let key = calendar.dateComponents([.year, .month, .day], from: entry.date)
            buckets[key, default: []].append(entry)
        }

        var daysByMonth: [DateComponents: [DayGroup]] = [:]
        for (dayKey, items) in buckets {
            let sorted = items.sorted { $0.savedAt > $1.savedAt }
            let dayDate = calendar.date(from: dayKey) ?? sorted[0].date
            dayFormatter.dateFormat = dayKey.year == currentYear ? "M월 d일 (E)" : "yyyy년 M월 d일 (E)"
            let dayGroup = DayGroup(
                id: dayKey,
                title: dayFormatter.string(from: dayDate),
                entries: sorted
            )
            var monthKey = DateComponents()
            monthKey.year = dayKey.year
            monthKey.month = dayKey.month
            daysByMonth[monthKey, default: []].append(dayGroup)
        }

        return daysByMonth
            .map { monthKey, days in
                MonthGroup(id: monthKey, days: days.sorted { ($0.id.day ?? 0) > ($1.id.day ?? 0) })
            }
            .sorted { $0.id.monthKey > $1.id.monthKey }
    }
}
