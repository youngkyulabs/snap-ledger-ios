import Foundation
import SwiftData
import Testing
@testable import SnapLedger

@MainActor
struct CategoryPresetStoreTests {
    private func cloudContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: CategoryPreset.self, CategoryBudget.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        return ModelContext(container)
    }

    private func localContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: AppSettings.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        return ModelContext(container)
    }

    @Test func addAppendsInOrderAndIgnoresDuplicates() throws {
        let cloud = try cloudContext()
        let store = CategoryPresetStore()
        store.add("식비", in: cloud)
        store.add("카페", in: cloud)
        store.add("식비", in: cloud) // Duplicate ignored
        #expect(try store.currentNames(in: cloud) == ["식비", "카페"])
    }

    @Test func removeDeletesRecord() throws {
        let cloud = try cloudContext()
        let store = CategoryPresetStore()
        store.add("식비", in: cloud)
        store.add("카페", in: cloud)
        store.remove("식비", in: cloud)
        #expect(try store.currentNames(in: cloud) == ["카페"])
    }

    @Test func reorderReassignsSortOrder() throws {
        let cloud = try cloudContext()
        let store = CategoryPresetStore()
        store.add("식비", in: cloud)
        store.add("카페", in: cloud)
        store.add("교통", in: cloud)
        store.reorder(["교통", "식비", "카페"], in: cloud)
        #expect(try store.currentNames(in: cloud) == ["교통", "식비", "카페"])
    }

    @Test func refreshCacheWritesNamesIntoSettings() throws {
        let cloud = try cloudContext()
        let local = try localContext()
        let settings = AppSettings(categoryPresets: [], hasMigratedToCloudStore: true)
        local.insert(settings)
        try local.save()

        let store = CategoryPresetStore()
        store.add("식비", in: cloud)
        store.add("카페", in: cloud)
        store.refreshCache(cloud: cloud, local: local)

        let fetched = try local.fetch(FetchDescriptor<AppSettings>()).first
        #expect(fetched?.categoryPresets == ["식비", "카페"])
    }

    @Test func refreshCacheKeepsCacheUntilPresetsMigrate() throws {
        // The cache still seeds the migration, so an empty cloud list must not overwrite it.
        let cloud = try cloudContext()
        let local = try localContext()
        local.insert(AppSettings(categoryPresets: ["내 카테고리"]))
        try local.save()

        CategoryPresetStore().refreshCache(cloud: cloud, local: local)

        let fetched = try local.fetch(FetchDescriptor<AppSettings>()).first
        #expect(fetched?.categoryPresets == ["내 카테고리"])
    }

    /// Two devices that each seeded the defaults leave two records per name after sync.
    private func contextWithSyncedDuplicates() throws -> ModelContext {
        let cloud = try cloudContext()
        for _ in 0..<2 {
            for (index, name) in ["식비", "카페", "교통"].enumerated() {
                cloud.insert(CategoryPreset(name: name, sortOrder: index))
            }
        }
        try cloud.save()
        return cloud
    }

    @Test func currentNamesListsSyncedDuplicatesOnce() throws {
        let cloud = try contextWithSyncedDuplicates()
        #expect(try CategoryPresetStore().currentNames(in: cloud) == ["식비", "카페", "교통"])
    }

    @Test func reorderMovesEverySyncedDuplicate() throws {
        let cloud = try contextWithSyncedDuplicates()
        let store = CategoryPresetStore()
        store.reorder(["카페", "교통", "식비"], in: cloud)
        #expect(try store.currentNames(in: cloud) == ["카페", "교통", "식비"])
    }
}
