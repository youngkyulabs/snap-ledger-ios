import Foundation

/// In-memory draft state for monthly reconciliation editor.
struct ReconciliationDraft: Equatable {
    var incomes: [IncomeItemDraft] = []
    var cards: [CardUsageItemDraft] = []
    var savings: [SavingsItemDraft] = []
    var note: String = ""
    var balances: [BalanceDraft] = []
    var adjustments: [AdjustmentDraft] = []

    /// Whether all draft fields are empty.
    var isEmpty: Bool {
        incomes.isEmpty && cards.isEmpty && savings.isEmpty
            && trimmedNote == nil
            && balances.isEmpty && adjustments.isEmpty
    }

    /// The note as stored; nil when blank.
    var trimmedNote: String? {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// This stored month with the changes from `loaded` to `edited` applied; an item changed on both sides takes the edited value.
    func applyingEdits(from loaded: ReconciliationDraft, to edited: ReconciliationDraft) -> ReconciliationDraft {
        ReconciliationDraft(
            incomes: incomes.applyingEdits(from: loaded.incomes, to: edited.incomes),
            cards: cards.applyingEdits(from: loaded.cards, to: edited.cards),
            savings: savings.applyingEdits(from: loaded.savings, to: edited.savings),
            note: edited.note == loaded.note ? note : edited.note,
            balances: balances.applyingEdits(from: loaded.balances, to: edited.balances),
            adjustments: adjustments.applyingEdits(from: loaded.adjustments, to: edited.adjustments)
        )
    }

    /// Computes reconciliation summary from unpersisted draft state.
    func summary(entries: [SavedEntry], month: Int, calendar: Calendar = .current) -> ReconciliationSummary {
        ReconciliationSummary.compute(
            entries: entries,
            input: ReconciliationSummaryInput(
                reconciliation: MonthlyReconciliation(monthKey: month, note: trimmedNote),
                balances: balances.map { AccountMonthlyBalance($0, monthKey: month) },
                adjustments: adjustments.map { CashAdjustment($0, monthKey: month) },
                savingsItems: savings.map { SavingsItem($0, monthKey: month) },
                cardItems: cards.map { CardUsageItem($0, monthKey: month) },
                incomeItems: incomes.map { IncomeItem($0, monthKey: month) }
            ),
            targetMonth: month,
            calendar: calendar
        )
    }
}

/// One editable item of a reconciliation. `id` is the stored row's id.
nonisolated protocol ReconciliationItemDraft: Identifiable, Equatable where ID == UUID {
    var sortOrder: Int { get set }
}

nonisolated struct IncomeItemDraft: ReconciliationItemDraft {
    var id = UUID()
    var title: String
    var amount: Int
    var sortOrder: Int = 0
}

nonisolated struct SavingsItemDraft: ReconciliationItemDraft {
    var id = UUID()
    var title: String
    var amount: Int
    var sortOrder: Int = 0
}

nonisolated struct CardUsageItemDraft: ReconciliationItemDraft {
    var id = UUID()
    var title: String
    var amount: Int
    /// Prior month's bill withdrawn during this month.
    var previousAmount: Int = 0
    var sortOrder: Int = 0
}

nonisolated struct BalanceDraft: ReconciliationItemDraft {
    var id = UUID()
    var accountName: String
    var sortOrder: Int = 0
    var opening: Int = 0
    var closing: Int = 0
    var interest: Int = 0
}

nonisolated struct AdjustmentDraft: ReconciliationItemDraft {
    var id = UUID()
    var title: String
    var direction: CashAdjustmentDirection
    var amount: Int
    var note: String?
    var sortOrder: Int = 0
}

extension Array where Element: ReconciliationItemDraft {
    /// Replaces the item with the same id, or appends a new one.
    mutating func upsert(_ item: Element) {
        if let index = firstIndex(where: { $0.id == item.id }) {
            self[index] = item
        } else {
            append(item)
        }
    }

    /// These stored items with the changes from `loaded` to `edited` applied.
    func applyingEdits(from loaded: [Element], to edited: [Element]) -> [Element] {
        let loadedByID = Dictionary(uniqueKeysWithValues: loaded.map { ($0.id, $0) })
        let editedByID = Dictionary(uniqueKeysWithValues: edited.map { ($0.id, $0) })
        let storedIDs = Set(map(\.id))

        var result = compactMap { item in
            guard let edit = editedByID[item.id] else {
                // Not in `edited`: added on another device, or removed here.
                return loadedByID[item.id] == nil ? item : nil
            }
            return edit == loadedByID[item.id] ? item : edit
        }
        // Added here, or edited here after another device removed it.
        result += edited.filter { !storedIDs.contains($0.id) && $0 != loadedByID[$0.id] }

        let keptOrder = loaded.map(\.id).filter { editedByID[$0] != nil }
        guard edited.map(\.id).filter({ loadedByID[$0] != nil }) != keptOrder else { return result }
        // Moved here: this order first, then items only the other device has.
        let resultByID = Dictionary(uniqueKeysWithValues: result.map { ($0.id, $0) })
        return edited.compactMap { resultByID[$0.id] } + result.filter { editedByID[$0.id] == nil }
    }
}
