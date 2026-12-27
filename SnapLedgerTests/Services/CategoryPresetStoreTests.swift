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

    @Test func refreshCacheKeepsCacheUntilDefaultsAreSeeded() throws {
        let cloud = try cloudContext()
        let local = try localContext()
        local.insert(AppSettings(categoryPresets: ["내 카테고리"]))
        try local.save()

        CategoryPresetStore().refreshCache(cloud: cloud, local: local)

        let fetched = try local.fetch(FetchDescriptor<AppSettings>()).first
        #expect(fetched?.categoryPresets == ["내 카테고리"])
    }

    /// One store holding both the settings row and the presets, as in the app.
    private func appContext() throws -> ModelContext {
        ModelContext(try ModelContainer(
            for: AppSettings.self, CategoryPreset.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        ))
    }

    @Test func seedsTheDefaultsOnceOnAFreshInstall() throws {
        let context = try appContext()
        let settings = try AppSettings.fetchOrCreate(in: context)
        let store = CategoryPresetStore()

        try store.seedDefaultsIfNeeded(settings, in: context)
        try store.seedDefaultsIfNeeded(settings, in: context)

        #expect(try context.fetchCount(FetchDescriptor<CategoryPreset>()) == AppSettings.defaultPresets.count)
        settings.categoryPresets = []
        store.refreshCache(cloud: context, local: context)
        #expect(settings.categoryPresets == AppSettings.defaultPresets)
    }

    @Test func seedingLeavesAListTheUserEmptied() throws {
        let context = try appContext()
        let settings = AppSettings(hasMigratedToCloudStore: true)
        context.insert(settings)

        try CategoryPresetStore().seedDefaultsIfNeeded(settings, in: context)

        #expect(try context.fetchCount(FetchDescriptor<CategoryPreset>()) == 0)
    }

    @Test func seedingKeepsPresetsThatAlreadySynced() throws {
        let context = try appContext()
        let settings = try AppSettings.fetchOrCreate(in: context)
        let store = CategoryPresetStore()
        store.add("여행", in: context)
        store.add("식비", in: context)

        try store.seedDefaultsIfNeeded(settings, in: context)

        #expect(try store.currentNames(in: context) == ["여행", "식비"])
        #expect(settings.hasMigratedToCloudStore)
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
