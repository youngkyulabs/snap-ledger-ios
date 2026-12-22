import Foundation
import Testing
import SwiftData
@testable import SnapLedger

@Suite struct AppSettingsTests {
    @Test func entriesMigrationFlagDefaultsFalse() {
        let settings = AppSettings()
        #expect(settings.hasMigratedEntriesToCloudStore == false)
    }

    @Test func phase3MigrationFlagsDefaultFalse() {
        let settings = AppSettings()
        #expect(settings.hasMigratedReconciliationToCloudStore == false)
        #expect(settings.hasMigratedMerchantsToCloudStore == false)
    }

    @MainActor
    @Test func fetchOrCreateKeepsOneRow() throws {
        let context = ModelContext(try ModelContainer(
            for: AppSettings.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        ))
        let created = try AppSettings.fetchOrCreate(in: context)
        #expect(try AppSettings.fetchOrCreate(in: context) === created)
        #expect(try context.fetch(FetchDescriptor<AppSettings>()).count == 1)
    }

    @Test func reminderTimeReadsAndWritesHourAndMinute() {
        let settings = AppSettings(reminderHour: 21, reminderMinute: 30)
        let parts = Calendar.current.dateComponents([.hour, .minute], from: settings.reminderTime)
        #expect(parts.hour == 21 && parts.minute == 30)

        settings.reminderTime = Calendar.current.date(from: DateComponents(hour: 8, minute: 5)) ?? .now
        #expect(settings.reminderHour == 8 && settings.reminderMinute == 5)
    }
}
