import Foundation
import SwiftData
import Testing
@testable import SnapLedger

/// Two devices that set the same month before syncing leave two rows for it.
@MainActor
struct CategoryBudgetCopiesTests {
    private let month = 202_612

    private func budget(_ limit: Int, editedAt seconds: TimeInterval) -> CategoryBudget {
        CategoryBudget(
            category: "식비", monthlyLimit: limit, effectiveFrom: month, updatedAt: Date(timeIntervalSince1970: seconds)
        )
    }

    private func makeContext(_ budgets: [CategoryBudget]) throws -> ModelContext {
        let context = ModelContext(try ModelContainer(
            for: CategoryBudget.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        ))
        budgets.forEach { context.insert($0) }
        try context.save()
        return context
    }

    @Test(arguments: [
        (first: (300_000, 1.0), second: (500_000, 2.0), expected: 500_000 as Int?),
        (first: (500_000, 1.0), second: (300_000, 2.0), expected: 300_000),
        // One edit time: any rule works as long as every device applies the same one.
        (first: (300_000, 1.0), second: (500_000, 1.0), expected: 500_000),
        // A limit cleared later stays cleared.
        (first: (300_000, 1.0), second: (0, 2.0), expected: nil),
    ])
    func theLatestEditWinsInAnyOrder(first: (Int, Double), second: (Int, Double), expected: Int?) {
        let a = budget(first.0, editedAt: first.1)
        let b = budget(second.0, editedAt: second.1)
        for budgets in [[a, b], [b, a]] {
            #expect(CategoryBudgetStore.resolveLimit(in: budgets, category: "식비", asOf: month) == expected)
            #expect(CategoryBudgetStore.totalLimit(in: budgets, asOf: month) == expected ?? 0)
        }
    }

    /// The other device's clock can run ahead, so its untouched copy must not outlive this edit.
    @Test func anEditReachesEveryCopyAndDeletesNone() throws {
        let ahead = Date.now.addingTimeInterval(3_600).timeIntervalSince1970
        let context = try makeContext([budget(300_000, editedAt: 1), budget(500_000, editedAt: ahead)])

        try CategoryBudgetStore().setLimit(100_000, for: "식비", effectiveFrom: month, in: context)

        let stored = try context.fetch(FetchDescriptor<CategoryBudget>())
        #expect(stored.map(\.monthlyLimit) == [100_000, 100_000])
        #expect(CategoryBudgetStore.resolveLimit(in: stored, category: "식비", asOf: month) == 100_000)
    }

    @Test func endingABudgetClearsEveryCopy() throws {
        let context = try makeContext([budget(300_000, editedAt: 1), budget(500_000, editedAt: 2)])

        try CategoryBudgetStore().endBudget(for: "식비", asOf: month, in: context)

        let stored = try context.fetch(FetchDescriptor<CategoryBudget>())
        #expect(CategoryBudgetStore.resolveLimit(in: stored, category: "식비", asOf: month) == nil)
    }

    /// Editing November stores the carried-over limit for December, which must lose to a December limit typed elsewhere.
    @Test func aCarriedOverRowLosesToALimitTypedOnAnotherDevice() throws {
        let context = try makeContext([
            CategoryBudget(category: "식비", monthlyLimit: 300_000, effectiveFrom: 202_601, updatedAt: .distantPast),
        ])
        let typedElsewhere = budget(500_000, editedAt: Date.now.addingTimeInterval(-300).timeIntervalSince1970)

        try CategoryBudgetStore().setLimitForSingleMonth(200_000, for: "식비", month: 202_611, in: context)
        #expect(CategoryBudgetStore.resolveLimit(
            in: try context.fetch(FetchDescriptor<CategoryBudget>()), category: "식비", asOf: month
        ) == 300_000)

        context.insert(typedElsewhere)
        let synced = try context.fetch(FetchDescriptor<CategoryBudget>())
        #expect(CategoryBudgetStore.resolveLimit(in: synced, category: "식비", asOf: month) == 500_000)
        #expect(CategoryBudgetStore.resolveLimit(in: synced, category: "식비", asOf: 202_611) == 200_000)
    }
}
