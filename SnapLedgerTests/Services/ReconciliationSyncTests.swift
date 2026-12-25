import Foundation
import SwiftData
import Testing
@testable import SnapLedger

/// Edits from two devices must meet on the same rows, because every sum adds up whatever rows exist.
@MainActor
struct ReconciliationSyncTests {
    private let store = ReconciliationStore()

    private func makeContext() throws -> ModelContext {
        ModelContext(try ModelContainer(
            for: Schema(AppSchema.models),
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        ))
    }

    private func fullDraft() -> ReconciliationDraft {
        ReconciliationDraft(
            incomes: [IncomeItemDraft(title: "월급", amount: 3_000_000)],
            cards: [CardUsageItemDraft(title: "신한", amount: 200_000, previousAmount: 100_000)],
            savings: [SavingsItemDraft(title: "적금", amount: 300_000)],
            note: "메모",
            balances: [BalanceDraft(accountName: "통장", opening: 1_000_000, closing: 900_000)],
            adjustments: [AdjustmentDraft(title: "환급", direction: .deposit, amount: 10_000)]
        )
    }

    private func persistentIDs(in context: ModelContext) throws -> Set<PersistentIdentifier> {
        var ids = Set(try context.fetch(FetchDescriptor<MonthlyReconciliation>()).map(\.persistentModelID))
        ids.formUnion(try context.fetch(FetchDescriptor<IncomeItem>()).map(\.persistentModelID))
        ids.formUnion(try context.fetch(FetchDescriptor<CardUsageItem>()).map(\.persistentModelID))
        ids.formUnion(try context.fetch(FetchDescriptor<SavingsItem>()).map(\.persistentModelID))
        ids.formUnion(try context.fetch(FetchDescriptor<AccountMonthlyBalance>()).map(\.persistentModelID))
        ids.formUnion(try context.fetch(FetchDescriptor<CashAdjustment>()).map(\.persistentModelID))
        return ids
    }

    @Test func editingAnItemKeepsEveryRow() throws {
        let context = try makeContext()
        try store.save(fullDraft(), month: 202_606, in: context)
        let before = try persistentIDs(in: context)

        var edited = try store.loadDraft(for: 202_606, in: context)
        edited.incomes[0].amount = 3_100_000
        edited.balances[0].closing = 800_000
        edited.note = "고친 메모"
        try store.save(edited, month: 202_606, in: context)

        #expect(try persistentIDs(in: context) == before)
        let reloaded = try store.loadDraft(for: 202_606, in: context)
        #expect(reloaded == edited)
    }

    @Test func removedItemDeletesOnlyItsRow() throws {
        let context = try makeContext()
        var draft = fullDraft()
        draft.incomes.append(IncomeItemDraft(title: "보너스", amount: 1))
        try store.save(draft, month: 202_606, in: context)

        draft.incomes.removeFirst()
        try store.save(draft, month: 202_606, in: context)

        #expect(try context.fetch(FetchDescriptor<IncomeItem>()).map(\.title) == ["보너스"])
        #expect(try context.fetch(FetchDescriptor<SavingsItem>()).count == 1)
    }

    /// Both devices open an untouched month offline, edit it, and sync afterwards.
    @Test func carriedForwardItemsFromTwoDevicesCountOnce() throws {
        let previous = fullDraft()
        let deviceA = try makeContext()
        let deviceB = try makeContext()
        for device in [deviceA, deviceB] {
            try store.save(previous, month: 202_605, in: device)
        }

        var draftA = try store.loadDraft(for: 202_606, in: deviceA)
        draftA.balances[0].closing = 500_000
        try store.save(draftA, month: 202_606, in: deviceA)
        let draftB = try store.loadDraft(for: 202_606, in: deviceB)
        try store.save(draftB, month: 202_606, in: deviceB)

        // Sync: device A receives device B's rows as separate records.
        try copyMonth(202_606, from: deviceB, to: deviceA)

        let merged = try store.loadDraft(for: 202_606, in: deviceA)
        #expect(merged.incomes.map(\.amount) == [3_000_000])
        #expect(merged.cards.count == 1 && merged.savings.count == 1 && merged.adjustments.count == 1)
        // The untouched prefill from device B must not hide the closing balance typed on device A.
        #expect(merged.balances.map(\.closing) == [500_000])

        let summary = ReconciliationSummary.compute(
            entries: [], input: try rawInput(for: 202_606, in: deviceA), targetMonth: 202_606
        )
        #expect(summary.actualSpending == merged.summary(entries: [], month: 202_606).actualSpending)
    }

    /// Each device would delete the other's copy, and after the next sync none would be left.
    @Test func savingAMergedMonthDeletesNoCopy() throws {
        let (deviceA, deviceB) = try makeDevicesSharingMay()
        for device in [deviceA, deviceB] {
            try store.save(try store.loadDraft(for: 202_606, in: device), month: 202_606, in: device)
        }
        try copyMonth(202_606, from: deviceB, to: deviceA)
        let before = try persistentIDs(in: deviceA)

        var draft = try store.loadDraft(for: 202_606, in: deviceA)
        draft.cards[0].amount = 50_000
        draft.note = "고친 메모"
        try store.save(draft, month: 202_606, in: deviceA)

        #expect(try persistentIDs(in: deviceA) == before)
        #expect(try store.loadDraft(for: 202_606, in: deviceA) == draft)
    }

    @Test func editingAMergedItemWritesEveryCopy() throws {
        let context = try makeContext()
        let id = UUID()
        context.insert(MonthlyReconciliation(monthKey: 202_606))
        for closing in [500, 900] {
            context.insert(AccountMonthlyBalance(
                id: id, monthKey: 202_606, accountName: "통장", openingBalance: 1_000, closingBalance: closing
            ))
        }
        try context.save()

        var draft = try store.loadDraft(for: 202_606, in: context)
        draft.balances[0].closing = 100
        try store.save(draft, month: 202_606, in: context)

        #expect(try context.fetch(FetchDescriptor<AccountMonthlyBalance>()).map(\.closingBalance) == [100, 100])
    }

    /// The copies arrive in a different order on each device.
    @Test func renamedCopyWithEqualBalancesReadsTheSameInAnyOrder() {
        let id = UUID()
        let copies = ["통장", "국민통장"].map {
            AccountMonthlyBalance(id: id, monthKey: 202_606, accountName: $0, openingBalance: 10, closingBalance: 10)
        }
        #expect(copies.current(for: 202_606).map(\.accountName) == copies.reversed().current(for: 202_606).map(\.accountName))
    }

    @Test func removingAMergedItemDeletesEveryCopy() throws {
        let context = try makeContext()
        let id = UUID()
        context.insert(MonthlyReconciliation(monthKey: 202_606, note: "메모"))
        context.insert(IncomeItem(id: id, monthKey: 202_606, title: "월급", amount: 1))
        context.insert(IncomeItem(id: id, monthKey: 202_606, title: "월급", amount: 2))
        try context.save()

        var draft = try store.loadDraft(for: 202_606, in: context)
        draft.incomes.removeAll()
        try store.save(draft, month: 202_606, in: context)

        #expect(try context.fetch(FetchDescriptor<IncomeItem>()).isEmpty)
    }

    /// Removing a row above only moves the untouched one, so it must not look newer than an entered amount.
    @Test func movingAnUntouchedItemDoesNotHideAnAmountFromAnotherDevice() throws {
        let (deviceA, deviceB) = try makeDevicesSharingMay(extraCard: "현대")

        var draftB = try store.loadDraft(for: 202_606, in: deviceB)
        try store.save(draftB, month: 202_606, in: deviceB)

        var draftA = try store.loadDraft(for: 202_606, in: deviceA)
        draftA.cards[1].amount = 100_000
        try store.save(draftA, month: 202_606, in: deviceA)

        draftB.cards.removeFirst()
        try store.save(draftB, month: 202_606, in: deviceB)
        try copyMonth(202_606, from: deviceB, to: deviceA)

        let merged = try store.loadDraft(for: 202_606, in: deviceA)
        #expect(merged.cards.first { $0.title == "현대" }?.amount == 100_000)
    }

    /// Two devices that synced May and have not opened June yet.
    private func makeDevicesSharingMay(extraCard: String? = nil) throws -> (ModelContext, ModelContext) {
        var may = fullDraft()
        if let extraCard { may.cards.append(CardUsageItemDraft(title: extraCard, amount: 1)) }
        let devices = (try makeContext(), try makeContext())
        try store.save(may, month: 202_605, in: devices.0)
        try store.save(may, month: 202_605, in: devices.1)
        return devices
    }

    /// Everything stored for the month, the way the ledger tab's queries hand it to the summary.
    private func rawInput(for month: Int, in context: ModelContext) throws -> ReconciliationSummaryInput {
        ReconciliationSummaryInput(
            reconciliation: try context.fetch(FetchDescriptor<MonthlyReconciliation>()).first { $0.monthKey == month },
            balances: try context.fetch(FetchDescriptor<AccountMonthlyBalance>()),
            adjustments: try context.fetch(FetchDescriptor<CashAdjustment>()),
            savingsItems: try context.fetch(FetchDescriptor<SavingsItem>()),
            cardItems: try context.fetch(FetchDescriptor<CardUsageItem>()),
            incomeItems: try context.fetch(FetchDescriptor<IncomeItem>())
        )
    }

    private func copyMonth(_ month: Int, from source: ModelContext, to target: ModelContext) throws {
        let input = try rawInput(for: month, in: source)
        if let header = input.reconciliation {
            target.insert(MonthlyReconciliation(id: header.id, monthKey: month, note: header.note))
        }
        for row in input.balances where row.monthKey == month {
            target.insert(AccountMonthlyBalance(
                id: row.id, monthKey: month, accountName: row.accountName, sortOrder: row.sortOrder,
                openingBalance: row.openingBalance, closingBalance: row.closingBalance, interestAmount: row.interestAmount
            ))
        }
        for row in input.adjustments where row.monthKey == month {
            target.insert(CashAdjustment(
                id: row.id, monthKey: month, title: row.title, direction: row.direction, amount: row.amount,
                sortOrder: row.sortOrder
            ))
        }
        for row in input.savingsItems where row.monthKey == month {
            target.insert(SavingsItem(
                id: row.id, monthKey: month, title: row.title, amount: row.amount,
                sortOrder: row.sortOrder, updatedAt: row.updatedAt
            ))
        }
        for row in input.cardItems where row.monthKey == month {
            target.insert(CardUsageItem(
                id: row.id, monthKey: month, title: row.title, amount: row.amount, previousAmount: row.previousAmount,
                sortOrder: row.sortOrder, updatedAt: row.updatedAt
            ))
        }
        for row in input.incomeItems where row.monthKey == month {
            target.insert(IncomeItem(
                id: row.id, monthKey: month, title: row.title, amount: row.amount,
                sortOrder: row.sortOrder, updatedAt: row.updatedAt
            ))
        }
        try target.save()
    }
}
