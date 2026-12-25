import Foundation
import SwiftData
import Testing
@testable import SnapLedger

/// The screen loads a month once, so a save must not undo what another device synced in after that.
@MainActor
struct ReconciliationStaleScreenTests {
    private let store = ReconciliationStore()
    private let month = 202_606

    private func makeContext() throws -> ModelContext {
        ModelContext(try ModelContainer(
            for: Schema(AppSchema.models),
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        ))
    }

    private func income(_ title: String, _ amount: Int = 1) -> IncomeItemDraft {
        IncomeItemDraft(title: title, amount: amount)
    }

    /// Saves `initial`, lets another device change it, then saves the screen's own edit of `initial`.
    private func save(
        _ initial: ReconciliationDraft,
        elsewhere: (inout ReconciliationDraft) -> Void,
        here: (inout ReconciliationDraft) -> Void
    ) throws -> ReconciliationDraft {
        let context = try makeContext()
        try store.save(initial, month: month, in: context)
        let loaded = try store.loadDraft(for: month, in: context)

        // Synced changes arrive through another context, while this one still holds the rows it read.
        let sync = ModelContext(context.container)
        var other = try store.loadDraft(for: month, in: sync)
        elsewhere(&other)
        try store.save(other, month: month, in: sync)

        var edited = loaded
        here(&edited)
        let returned = try store.saveEdits(edited, since: loaded, month: month, in: context)
        #expect(try store.loadDraft(for: month, in: context) == returned)
        return returned
    }

    @Test func itemEditedElsewhereKeepsItsValue() throws {
        let initial = ReconciliationDraft(
            incomes: [income("월급", 3_000_000)], cards: [CardUsageItemDraft(title: "신한", amount: 0)]
        )
        let result = try save(
            initial,
            elsewhere: { $0.cards[0].amount = 100_000; $0.note = "다른 기기 메모" },
            here: { $0.incomes[0].amount = 3_100_000 }
        )
        #expect(result.cards.map(\.amount) == [100_000])
        #expect(result.incomes.map(\.amount) == [3_100_000])
        #expect(result.note == "다른 기기 메모")
    }

    @Test func itemsAddedAndRemovedElsewhereStayThatWay() throws {
        let initial = ReconciliationDraft(incomes: [income("월급"), income("부수입"), income("이자")])
        let result = try save(
            initial,
            elsewhere: { $0.incomes.remove(at: 1); $0.incomes.append(self.income("보너스")) },
            here: { $0.incomes[0].amount = 5 }
        )
        #expect(result.incomes.map(\.title) == ["월급", "이자", "보너스"])
        #expect(result.incomes.map(\.amount) == [5, 1, 1])
    }

    @Test func itemsAddedAndRemovedHereAreSaved() throws {
        let initial = ReconciliationDraft(incomes: [income("월급"), income("부수입")])
        let result = try save(
            initial,
            elsewhere: { $0.incomes[1].amount = 9 },
            here: { $0.incomes.removeFirst(); $0.incomes.append(self.income("환급")) }
        )
        #expect(result.incomes.map(\.title) == ["부수입", "환급"])
        #expect(result.incomes.map(\.amount) == [9, 1])
    }

    @Test func orderChangedElsewhereStaysWhenNothingMovedHere() throws {
        let initial = ReconciliationDraft(incomes: [income("월급"), income("부수입")])
        let result = try save(
            initial, elsewhere: { $0.incomes.reverse() }, here: { $0.incomes[0].amount = 5 }
        )
        #expect(result.incomes.map(\.title) == ["부수입", "월급"])
    }

    @Test func orderChangedHereIsSaved() throws {
        let initial = ReconciliationDraft(incomes: [income("월급"), income("부수입")])
        let result = try save(
            initial, elsewhere: { $0.incomes.append(self.income("보너스")) }, here: { $0.incomes.reverse() }
        )
        #expect(result.incomes.map(\.title) == ["부수입", "월급", "보너스"])
    }

    /// An empty month stores nothing, which must not bring last month's items back to the open screen.
    @Test func removingEveryCarriedOverItemLeavesTheMonthEmpty() throws {
        let context = try makeContext()
        try store.save(ReconciliationDraft(incomes: [income("월급"), income("부수입")]), month: 202_605, in: context)
        var loaded = try store.loadDraft(for: month, in: context)
        for _ in 0..<2 {
            var edited = loaded
            edited.incomes.removeFirst()
            loaded = try store.saveEdits(edited, since: loaded, month: month, in: context)
        }
        #expect(loaded.isEmpty)

        var edited = loaded
        edited.incomes.append(income("환급"))
        let result = try store.saveEdits(edited, since: loaded, month: month, in: context)
        #expect(result.incomes.map(\.title) == ["환급"])
    }

    /// Nothing is stored for a new month yet, so an edit saves the carried-over items along with it.
    @Test func firstEditOfAMonthSavesCarriedOverItems() throws {
        let context = try makeContext()
        try store.save(
            ReconciliationDraft(incomes: [income("월급", 3)], cards: [CardUsageItemDraft(title: "신한", amount: 7)]),
            month: 202_605, in: context
        )
        let loaded = try store.loadDraft(for: month, in: context)
        var edited = loaded
        edited.cards[0].amount = 9

        let result = try store.saveEdits(edited, since: loaded, month: month, in: context)

        #expect(result.incomes.map(\.amount) == [3])
        #expect(result.cards.map(\.amount) == [9])
        #expect(try context.fetch(FetchDescriptor<IncomeItem>()).count == 2)
    }
}
