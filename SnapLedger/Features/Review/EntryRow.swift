import SwiftUI
import SwiftData

struct EntryRow: View {
    let entry: ParsedEntry

    private var category: String? {
        guard let category = entry.category, !category.isEmpty else { return nil }
        return category
    }

    private var note: String? {
        guard let note = entry.note, !note.isEmpty else { return nil }
        return note
    }

    /// Shows the year only when it is not this one, so a date a year off stands out.
    private var dateFormat: Date.FormatStyle {
        let format = Date.FormatStyle.dateTime.month().day().weekday(.abbreviated).locale(Locale(identifier: "ko_KR"))
        return Calendar.current.isDate(entry.date, equalTo: .now, toGranularity: .year) ? format : format.year()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(entry.merchant)
                    .font(.body)
                Spacer()
                Text("\(entry.amount.formatted(.number))원")
                    .font(.body.monospacedDigit())
            }
            if category != nil || note != nil {
                HStack(spacing: 6) {
                    if let category {
                        CategoryChip(category: category)
                    }
                    if let note {
                        NotePreview(note: note)
                    }
                }
            }
            HStack(spacing: 4) {
                Text(entry.date, format: dateFormat)
                    .foregroundStyle(.secondary)
                if let warning = ReviewDateCheck.status(for: entry.date, now: entry.createdAt).warningMessage {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .accessibilityLabel(warning)
                }
            }
            .font(.caption)
        }
        .padding(.vertical, 2)
        .contentShape(.rect)
    }
}
