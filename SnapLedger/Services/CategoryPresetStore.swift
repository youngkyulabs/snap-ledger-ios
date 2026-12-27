import Foundation
import OSLog
import SwiftData

private let log = Logger(subsystem: "com.youngkyu.snapledger", category: "presets")

/// Manages category preset records and syncs with local cache.
@MainActor
struct CategoryPresetStore {
    private func sortedPresets(in cloud: ModelContext) throws -> [CategoryPreset] {
        try cloud.fetch(FetchDescriptor<CategoryPreset>())
            .sorted { ($0.sortOrder, $0.name) < ($1.sortOrder, $1.name) }
    }

    /// Returns category names ordered by sortOrder.
    func currentNames(in cloud: ModelContext) throws -> [String] {
        Self.uniqueNames(try sortedPresets(in: cloud))
    }

    /// Names in order, each once: devices that seeded the defaults separately leave one record per device after sync.
    static func uniqueNames(_ presets: [CategoryPreset]) -> [String] {
        var seen: Set<String> = []
        return presets.map(\.name).filter { seen.insert($0).inserted }
    }

    /// Creates the default presets once per install, so presets the user deleted later do not come back.
    func seedDefaultsIfNeeded(_ settings: AppSettings, in context: ModelContext) throws {
        guard !settings.hasMigratedToCloudStore else { return }
        if try context.fetchCount(FetchDescriptor<CategoryPreset>()) == 0 {
            for (index, name) in AppSettings.defaultPresets.enumerated() {
                context.insert(CategoryPreset(name: name, sortOrder: index))
            }
        }
        settings.hasMigratedToCloudStore = true
        try context.save()
    }

    /// Appends a new category preset.
    func add(_ name: String, in cloud: ModelContext) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            let presets = try sortedPresets(in: cloud)
            guard !presets.contains(where: { $0.name == trimmed }) else { return }
            let nextOrder = (presets.map(\.sortOrder).max() ?? -1) + 1
            cloud.insert(CategoryPreset(name: trimmed, sortOrder: nextOrder))
            try cloud.save()
        } catch {
            log.error("preset add failed: \(String(describing: error))")
        }
    }

    /// Deletes the category preset with the specified name.
    func remove(_ name: String, in cloud: ModelContext) {
        do {
            for preset in try sortedPresets(in: cloud) where preset.name == name {
                cloud.delete(preset)
            }
            try cloud.save()
        } catch {
            log.error("preset remove failed: \(String(describing: error))")
        }
    }

    /// Reorders category presets by name list.
    func reorder(_ orderedNames: [String], in cloud: ModelContext) {
        do {
            let byName = Dictionary(grouping: try sortedPresets(in: cloud), by: \.name)
            for (index, name) in orderedNames.enumerated() {
                byName[name]?.forEach { $0.sortOrder = index }
            }
            try cloud.save()
        } catch {
            log.error("preset reorder failed: \(String(describing: error))")
        }
    }

    /// Syncs local AppSettings cache with the latest presets; a failed read leaves the cache untouched.
    func refreshCache(cloud: ModelContext, local: ModelContext) {
        do {
            // Until the defaults are seeded, an empty list does not mean the user has no categories.
            guard let settings = try local.fetch(FetchDescriptor<AppSettings>()).first,
                  settings.hasMigratedToCloudStore else { return }
            settings.categoryPresets = try currentNames(in: cloud)
            try local.save()
        } catch {
            log.error("preset cache refresh failed: \(String(describing: error))")
        }
    }
}
