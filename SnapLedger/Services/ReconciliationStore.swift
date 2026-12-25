import Foundation
import OSLog
import SwiftData

private let log = Logger(subsystem: "com.youngkyu.snapledger", category: "reconciliation")

@MainActor
struct ReconciliationStore {
    // MARK: - Load (DB -> Draft)

    /// Loads or carries forward draft state for the given month; a failed read throws, because saving a draft replaces the whole month.
    func loadDraft(for month: Int, in context: ModelContext) throws -> ReconciliationDraft {
        let input = try summaryInput(for: month, in: context)
        guard !input.isEmpty else { return try carryForwardDraft(for: month, in: context) }
        return ReconciliationDraft(
            incomes: input.incomeItems.map(\.draft),
            cards: input.cardItems.map(\.draft),
            savings: input.savingsItems.map(\.draft),
            note: input.reconciliation?.note ?? "",
            balances: input.balances.map(\.draft),
            adjustments: input.adjustments.map(\.draft)
        )
    }

    /// Prefills draft state using previous month balances and items, which keep their ids.
    private func carryForwardDraft(for month: Int, in context: ModelContext) throws -> ReconciliationDraft {
        let previous = try summaryInput(for: Self.previousMonthKey(month), in: context)
        return ReconciliationDraft(
            incomes: previous.incomeItems.map(\.draft),
            // Last month's usage becomes this month's expected bill; the user corrects it if it differs.
            cards: previous.cardItems.map {
                var card = $0.draft
                card.previousAmount = card.amount
                card.amount = 0
                return card
            },
            savings: previous.savingsItems.map(\.draft),
            balances: previous.balances.map {
                var balance = $0.draft
                balance.opening = balance.closing
                balance.interest = 0
                return balance
            },
            adjustments: previous.adjustments.map {
                var adjustment = $0.draft
                adjustment.amount = 0
                adjustment.note = nil
                return adjustment
            }
        )
    }

    /// The month's stored rows, one per item.
    func summaryInput(for month: Int, in context: ModelContext) throws -> ReconciliationSummaryInput {
        ReconciliationSummaryInput(
            reconciliation: try headers(for: month, in: context).first,
            balances: try context.fetch(FetchDescriptor<AccountMonthlyBalance>()).current(for: month),
            adjustments: try context.fetch(FetchDescriptor<CashAdjustment>()).current(for: month),
            savingsItems: try context.fetch(FetchDescriptor<SavingsItem>()).current(for: month),
            cardItems: try context.fetch(FetchDescriptor<CardUsageItem>()).current(for: month),
            incomeItems: try context.fetch(FetchDescriptor<IncomeItem>()).current(for: month)
        )
    }

    /// The month's headers, latest first; two devices may have stored one each.
    private func headers(for month: Int, in context: ModelContext) throws -> [MonthlyReconciliation] {
        try context.fetch(FetchDescriptor<MonthlyReconciliation>())
            .filter { $0.monthKey == month }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    // MARK: - Save (Draft -> DB + CSV)

    /// Saves reconciliation draft to SwiftData and exports CSV.
    @discardableResult
    func save(
        _ draft: ReconciliationDraft,
        month: Int,
        in context: ModelContext
    ) throws -> Bool {
        try stage(draft, for: month, in: context)
        try context.save()
        return exportBestEffort(month: month, in: context)
    }

    /// Makes the month's rows match the draft, keeping the rows of every item that stays. Copies of one item are kept:
    /// two devices that each deleted the other's copy would leave none.
    private func stage(_ draft: ReconciliationDraft, for month: Int, in context: ModelContext) throws {
        guard !draft.isEmpty else {
            try deleteMonth(month, in: context)
            return
        }
        let headers = try headers(for: month, in: context)
        // Only a month's first save can store carried-over values the user has not touched.
        let prefill = headers.isEmpty ? try carryForwardDraft(for: month, in: context) : ReconciliationDraft()

        if headers.isEmpty {
            context.insert(MonthlyReconciliation(monthKey: month, note: draft.trimmedNote))
        } else if headers.first?.note != draft.trimmedNote {
            for header in headers {
                header.note = draft.trimmedNote
                header.updatedAt = .now
            }
        }
        try stage(draft.incomes, prefill: prefill.incomes, as: IncomeItem.self, for: month, in: context)
        try stage(draft.cards, prefill: prefill.cards, as: CardUsageItem.self, for: month, in: context)
        try stage(draft.savings, prefill: prefill.savings, as: SavingsItem.self, for: month, in: context)
        try stage(draft.balances, prefill: prefill.balances, as: AccountMonthlyBalance.self, for: month, in: context)
        try stage(draft.adjustments, prefill: prefill.adjustments, as: CashAdjustment.self, for: month, in: context)
    }

    private func stage<Row: ReconciliationRow>(
        _ drafts: [Row.Draft],
        prefill: [Row.Draft],
        as _: Row.Type,
        for month: Int,
        in context: ModelContext
    ) throws {
        let stored = try context.fetch(FetchDescriptor<Row>()).filter { $0.monthKey == month }
        let current = Dictionary(uniqueKeysWithValues: stored.current(for: month).map { ($0.id, $0.draft) })
        var copies = Dictionary(grouping: stored, by: \.id)
        for (index, item) in drafts.enumerated() {
            var draft = item
            draft.sortOrder = index
            guard let rows = copies.removeValue(forKey: draft.id), var before = current[draft.id] else {
                let row = Row(draft, monthKey: month)
                if prefill.contains(item) { row.markPrefilled() }
                context.insert(row)
                continue
            }
            // A move alone must not make an untouched item look newly edited.
            before.sortOrder = index
            if before != draft {
                rows.forEach { $0.update(from: draft) }
            } else {
                rows.filter { $0.sortOrder != index }.forEach { $0.sortOrder = index }
            }
        }
        copies.values.joined().forEach { context.delete($0) }
    }

    /// Best-effort export of reconciliation and budget CSV.
    private func exportBestEffort(month: Int, in context: ModelContext) -> Bool {
        let key = Self.monthString(from: month)
        do {
            try CSVFolderAccess.withFolder(in: context) { folderURL in
                let sync = SyncCoordinator()
                try sync.exportReconciliationMonths([key], folderURL: folderURL, in: context)
                try sync.exportBudgetMonths([key], folderURL: folderURL, in: context)
            }
            return true
        } catch CSVFolderAccess.AccessError.noCSVFolder {
            // Skip silently if no folder is configured
            return false
        } catch {
            log.error("정산 CSV export(best-effort) failed: \(String(describing: error))")
            return false
        }
    }

    func rows(for month: Int, in context: ModelContext) throws -> [ReconciliationCSVRow] {
        let input = try summaryInput(for: month, in: context)

        var rows: [ReconciliationCSVRow] = []
        for income in input.incomeItems {
            rows.append(
                ReconciliationCSVRow(kind: .income, title: income.title, amount: income.amount)
            )
        }
        for card in input.cardItems {
            rows.append(
                ReconciliationCSVRow(kind: .creditCard, title: card.title, amount: card.amount)
            )
            // Emit the prior bill as its own row so the 6-column shape stays intact.
            if card.previousAmount != 0 {
                rows.append(
                    ReconciliationCSVRow(
                        kind: .previousCreditCard, title: card.title, amount: card.previousAmount
                    )
                )
            }
        }
        for item in input.savingsItems {
            rows.append(
                ReconciliationCSVRow(kind: .savings, title: item.title, amount: item.amount)
            )
        }
        for balance in input.balances {
            rows.append(
                ReconciliationCSVRow(
                    kind: .openingBalance,
                    account: balance.accountName,
                    amount: balance.openingBalance
                )
            )
            rows.append(
                ReconciliationCSVRow(
                    kind: .closingBalance,
                    account: balance.accountName,
                    amount: balance.closingBalance
                )
            )
            rows.append(
                ReconciliationCSVRow(kind: .interest, account: balance.accountName, amount: balance.interestAmount)
            )
        }
        for adjustment in input.adjustments {
            rows.append(
                ReconciliationCSVRow(
                    kind: .cashAdjustment,
                    title: adjustment.title,
                    direction: adjustment.direction,
                    amount: adjustment.amount,
                    note: adjustment.note
                )
            )
        }
        if let note = input.reconciliation?.note, !note.isEmpty {
            rows.append(ReconciliationCSVRow(kind: .monthNote, note: note))
        }
        return rows
    }

    /// Deletes all reconciliation and item records for the month; every table is read first, so a failed read stages nothing.
    func deleteMonth(_ month: Int, in context: ModelContext) throws {
        let reconciliations = try context.fetch(FetchDescriptor<MonthlyReconciliation>()).filter { $0.monthKey == month }
        let rows: [any PersistentModel] = try rows(AccountMonthlyBalance.self, for: month, in: context)
            + rows(CashAdjustment.self, for: month, in: context)
            + rows(SavingsItem.self, for: month, in: context)
            + rows(CardUsageItem.self, for: month, in: context)
            + rows(IncomeItem.self, for: month, in: context)
        reconciliations.forEach { context.delete($0) }
        rows.forEach { context.delete($0) }
    }

    /// Every stored row of the month, duplicate copies included.
    private func rows<Row: ReconciliationRow>(
        _: Row.Type, for month: Int, in context: ModelContext
    ) throws -> [any PersistentModel] {
        try context.fetch(FetchDescriptor<Row>()).filter { $0.monthKey == month }
    }

    static func monthString(from key: Int) -> String {
        "\((key / 100).zeroPadded(4))-\((key % 100).zeroPadded(2))"
    }

    static func previousMonthKey(_ key: Int) -> Int {
        let year = key / 100
        let month = key % 100
        if month == 1 { return (year - 1) * 100 + 12 }
        return year * 100 + month - 1
    }
}
