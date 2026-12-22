import Foundation
import OSLog
import SwiftData

private let log = Logger(subsystem: "com.youngkyu.snapledger", category: "migration")

/// Launch-time steps: read the unmigrated store before the two-store container opens, then copy it over.
extension CloudStoreMigration {
    /// Legacy rows per migration group; nil skips that group this launch.
    struct LegacySnapshot {
        let budgets: [BudgetSnapshot]?
        let presets: [String]
        let entries: [EntrySnapshot]?
        let reconciliation: ReconciliationGroup?
        let merchants: [MerchantSnapshot]?
    }

    /// Reconciliation tables, read together because they migrate as one group.
    struct ReconciliationGroup {
        let reconciliations: [ReconciliationSnapshot]
        let accountBalances: [AccountBalanceSnapshot]
        let cashAdjustments: [CashAdjustmentSnapshot]
        let savings: [LineItemSnapshot]
        let cardUsage: [LineItemSnapshot]
        let income: [LineItemSnapshot]
    }

    /// Reads unmigrated legacy data into an in-memory snapshot.
    @MainActor
    static func snapshotLegacyIfNeeded() -> LegacySnapshot? {
        let schema = Schema(AppSchema.models)
        let config = ModelConfiguration(
            schema: schema,
            groupContainer: .identifier(AppGroup.identifier),
            cloudKitDatabase: .none
        )
        guard let container = try? ModelContainer(for: schema, configurations: config) else { return nil }
        let context = ModelContext(container)

        let settings: AppSettings?
        do {
            settings = try context.fetch(FetchDescriptor<AppSettings>()).first
        } catch {
            log.error("설정 읽기 실패 — 이번 실행에서는 마이그레이션을 건너뜁니다: \(String(describing: error))")
            return nil
        }
        let needBudgets = settings?.hasMigratedToCloudStore != true
        let needEntries = settings?.hasMigratedEntriesToCloudStore != true
        let needReconciliation = settings?.hasMigratedReconciliationToCloudStore != true
        let needMerchants = settings?.hasMigratedMerchantsToCloudStore != true
        guard needBudgets || needEntries || needReconciliation || needMerchants else { return nil }

        let presetsRaw = settings?.categoryPresets ?? AppSettings.defaultPresets
        // Groups are read separately so one unreadable table does not hold back the others.
        let snapshot = LegacySnapshot(
            budgets: readGroup("예산", when: needBudgets) { try snapshotBudgets(from: context) },
            presets: presetsRaw.isEmpty ? AppSettings.defaultPresets : presetsRaw,
            entries: readGroup("지출", when: needEntries) { try snapshotEntries(from: context) },
            reconciliation: readGroup("정산", when: needReconciliation) {
                try ReconciliationGroup(
                    reconciliations: snapshotReconciliations(from: context),
                    accountBalances: snapshotAccountBalances(from: context),
                    cashAdjustments: snapshotCashAdjustments(from: context),
                    savings: snapshotSavings(from: context),
                    cardUsage: snapshotCardUsage(from: context),
                    income: snapshotIncome(from: context)
                )
            },
            merchants: readGroup("가맹점 학습", when: needMerchants) { try snapshotMerchants(from: context) }
        )
        let hasWork = snapshot.budgets != nil || snapshot.entries != nil
            || snapshot.reconciliation != nil || snapshot.merchants != nil
        return hasWork ? snapshot : nil
    }

    /// Reads one group when it still needs migrating; a failed read skips it this launch so the next launch retries it.
    @MainActor
    private static func readGroup<T>(_ name: String, when needed: Bool, _ read: () throws -> T) -> T? {
        guard needed else { return nil }
        do {
            return try read()
        } catch {
            log.error("\(name) 레거시 읽기 실패 — 다음 실행에서 다시 시도합니다: \(String(describing: error))")
            return nil
        }
    }

    /// Migrates snapshot data into new stores and sets completion flags.
    @MainActor
    static func run(_ legacy: LegacySnapshot, in container: ModelContainer) {
        let context = ModelContext(container)
        let settings: AppSettings
        do {
            if let existing = try context.fetch(FetchDescriptor<AppSettings>()).first {
                settings = existing
            } else {
                settings = AppSettings()
                context.insert(settings)
                // Commit the new row now so a group's rollback cannot discard it.
                try context.save()
            }
        } catch {
            log.error("설정 준비 실패 — 마이그레이션을 다음 실행으로 미룹니다: \(String(describing: error))")
            return
        }
        // Each group commits its rows and its flag in one save; a failure rolls the group back so the next launch retries it.
        if let budgets = legacy.budgets {
            migrateGroup("예산", in: context) {
                try copyBudgets(budgets, into: context)
                try seedPresets(legacy.presets, into: context)
                settings.hasMigratedToCloudStore = true
            }
        }
        if let entries = legacy.entries {
            migrateGroup("지출", in: context) {
                try copyEntries(entries, into: context)
                settings.hasMigratedEntriesToCloudStore = true
            }
        }
        if let group = legacy.reconciliation {
            migrateGroup("정산", in: context) {
                try copyReconciliations(group.reconciliations, into: context)
                try copyAccountBalances(group.accountBalances, into: context)
                try copyCashAdjustments(group.cashAdjustments, into: context)
                try copySavings(group.savings, into: context)
                try copyCardUsage(group.cardUsage, into: context)
                try copyIncome(group.income, into: context)
                settings.hasMigratedReconciliationToCloudStore = true
            }
        }
        if let merchants = legacy.merchants {
            migrateGroup("가맹점 학습", in: context) {
                try copyMerchants(merchants, into: context)
                settings.hasMigratedMerchantsToCloudStore = true
            }
        }
    }

    @MainActor
    private static func migrateGroup(_ name: String, in context: ModelContext, _ body: () throws -> Void) {
        do {
            try body()
            try context.save()
        } catch {
            context.rollback()
            log.error("\(name) 마이그레이션 실패: \(String(describing: error))")
        }
    }
}
