import Foundation
import Testing
@testable import SnapLedger

struct ReconciliationDraftTests {
    @Test func upsertReplacesTheItemWithTheSameID() {
        var items = [IncomeItemDraft(title: "월급", amount: 1), IncomeItemDraft(title: "보너스", amount: 2)]
        var edited = items[0]
        edited.amount = 10
        items.upsert(edited)
        #expect(items.map(\.amount) == [10, 2])
    }

    @Test func upsertAppendsANewItem() {
        var items = [IncomeItemDraft(title: "월급", amount: 1)]
        items.upsert(IncomeItemDraft(title: "월급", amount: 1))
        #expect(items.count == 2)
    }
}
