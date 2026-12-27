import Foundation
import SwiftData
import Testing
@testable import SnapLedger

@MainActor
struct SyncCoordinatorChangeFolderTests {
    /// Settings without a folder, plus one May 2026 entry to backfill.
    private func makeContext() throws -> (ModelContext, AppSettings) {
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let context = ModelContext(try ModelContainer(for: Schema(AppSchema.models), configurations: [config]))
        let settings = try AppSettings.fetchOrCreate(in: context)
        let day = Calendar.current.date(from: DateComponents(year: 2026, month: 5, day: 17, hour: 12)) ?? .now
        context.insert(SavedEntry(date: day, amount: 5500, merchant: "스타벅스", csvFile: "expenses-2026-05.csv"))
        try context.save()
        return (context, settings)
    }

    private func makeFolder() throws -> URL {
        let url = URL.temporaryDirectory.appending(path: "ChangeFolder-\(UUID())", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func registersTheFolderAndBackfillsIt() throws {
        let (context, settings) = try makeContext()
        let folder = try makeFolder()

        #expect(SyncCoordinator().changeFolder(to: folder, settings: settings, in: context) == nil)

        #expect(settings.csvFolderBookmark != nil)
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "expenses-2026-05.csv").path))
    }

    @Test func reportsAFolderThatCannotBeRegistered() throws {
        let (context, settings) = try makeContext()
        let missing = URL.temporaryDirectory.appending(path: "missing-\(UUID())", directoryHint: .isDirectory)

        let message = try #require(SyncCoordinator().changeFolder(to: missing, settings: settings, in: context))

        #expect(message.hasPrefix("폴더를 등록하지 못했어요"))
        #expect(settings.csvFolderBookmark == nil)
    }

    @Test func reportsAFailedBackfillAndKeepsTheFolder() throws {
        let (context, settings) = try makeContext()
        let folder = try makeFolder()
        // A non-empty directory in the file's place cannot be replaced by the export.
        let blocker = folder.appending(path: "expenses-2026-05.csv", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: blocker.appending(path: "child", directoryHint: .isDirectory), withIntermediateDirectories: true
        )

        let message = try #require(SyncCoordinator().changeFolder(to: folder, settings: settings, in: context))

        #expect(message.hasPrefix("폴더는 등록했지만"))
        #expect(settings.csvFolderBookmark != nil)
    }
}
