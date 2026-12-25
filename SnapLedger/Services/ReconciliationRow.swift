import Foundation
import SwiftData

/// A stored reconciliation item. `id` names the item and stays the same when it carries over to the next month,
/// so two devices that fill in one month separately store copies that `current(for:)` recognizes as one item.
protocol ReconciliationRow: PersistentModel where ID == UUID {
    associatedtype Draft: ReconciliationItemDraft

    var monthKey: Int { get }
    var sortOrder: Int { get set }
    /// Name shown for the item; breaks sort order ties.
    var label: String { get }
    var draft: Draft { get }

    init(_ draft: Draft, monthKey: Int)
    /// Overwrites the row with an edited draft and dates it now where the row stores an edit time.
    func update(from draft: Draft)
    /// Marks a row stored with untouched carried-over values, so an edited copy wins over it.
    func markPrefilled()
    /// Whether this copy wins over another copy of the same item. Every device must pick the same one.
    func supersedes(_ other: Self) -> Bool
}

extension Sequence where Element: ReconciliationRow {
    /// The month's rows in display order, one per item.
    func current(for month: Int) -> [Element] {
        Dictionary(filter { $0.monthKey == month }.map { ($0.id, $0) }) { $1.supersedes($0) ? $1 : $0 }
            .values
            .sorted { ($0.sortOrder, $0.label, $0.id.uuidString) < ($1.sortOrder, $1.label, $1.id.uuidString) }
    }
}

/// `updatedAt` of a row holding untouched carried-over values.
private let prefilledDate = Date(timeIntervalSince1970: 0)

extension IncomeItem: ReconciliationRow {
    var label: String { title }
    var draft: IncomeItemDraft { IncomeItemDraft(id: id, title: title, amount: amount, sortOrder: sortOrder) }

    convenience init(_ draft: IncomeItemDraft, monthKey: Int) {
        self.init(id: draft.id, monthKey: monthKey, title: draft.title, amount: draft.amount, sortOrder: draft.sortOrder)
    }

    func update(from draft: IncomeItemDraft) {
        title = draft.title
        amount = draft.amount
        sortOrder = draft.sortOrder
        updatedAt = .now
    }

    func markPrefilled() { updatedAt = prefilledDate }

    func supersedes(_ other: IncomeItem) -> Bool {
        (updatedAt, amount) > (other.updatedAt, other.amount)
    }
}

extension SavingsItem: ReconciliationRow {
    var label: String { title }
    var draft: SavingsItemDraft { SavingsItemDraft(id: id, title: title, amount: amount, sortOrder: sortOrder) }

    convenience init(_ draft: SavingsItemDraft, monthKey: Int) {
        self.init(id: draft.id, monthKey: monthKey, title: draft.title, amount: draft.amount, sortOrder: draft.sortOrder)
    }

    func update(from draft: SavingsItemDraft) {
        title = draft.title
        amount = draft.amount
        sortOrder = draft.sortOrder
        updatedAt = .now
    }

    func markPrefilled() { updatedAt = prefilledDate }

    func supersedes(_ other: SavingsItem) -> Bool {
        (updatedAt, amount) > (other.updatedAt, other.amount)
    }
}

extension CardUsageItem: ReconciliationRow {
    var label: String { title }
    var draft: CardUsageItemDraft {
        CardUsageItemDraft(
            id: id, title: title, amount: amount, previousAmount: previousAmount, sortOrder: sortOrder
        )
    }

    convenience init(_ draft: CardUsageItemDraft, monthKey: Int) {
        self.init(
            id: draft.id, monthKey: monthKey, title: draft.title, amount: draft.amount,
            previousAmount: draft.previousAmount, sortOrder: draft.sortOrder
        )
    }

    func update(from draft: CardUsageItemDraft) {
        title = draft.title
        amount = draft.amount
        previousAmount = draft.previousAmount
        sortOrder = draft.sortOrder
        updatedAt = .now
    }

    func markPrefilled() { updatedAt = prefilledDate }

    func supersedes(_ other: CardUsageItem) -> Bool {
        (updatedAt, amount, previousAmount) > (other.updatedAt, other.amount, other.previousAmount)
    }
}

extension AccountMonthlyBalance: ReconciliationRow {
    var label: String { accountName }
    var draft: BalanceDraft {
        BalanceDraft(
            id: id, accountName: accountName, sortOrder: sortOrder,
            opening: openingBalance, closing: closingBalance, interest: interestAmount
        )
    }

    convenience init(_ draft: BalanceDraft, monthKey: Int) {
        self.init(
            id: draft.id, monthKey: monthKey, accountName: draft.accountName, sortOrder: draft.sortOrder,
            openingBalance: draft.opening, closingBalance: draft.closing, interestAmount: draft.interest
        )
    }

    func update(from draft: BalanceDraft) {
        accountName = draft.accountName
        sortOrder = draft.sortOrder
        openingBalance = draft.opening
        closingBalance = draft.closing
        interestAmount = draft.interest
    }

    /// Nothing to mark: a carried-over balance is recognizable by its values.
    func markPrefilled() {}

    private var isEntered: Bool { openingBalance != closingBalance || interestAmount != 0 }

    /// The row stores no edit time, so a copy with entered values wins, then the larger values; the name breaks ties.
    func supersedes(_ other: AccountMonthlyBalance) -> Bool {
        if isEntered != other.isEntered { return isEntered }
        return (closingBalance, openingBalance, interestAmount, accountName)
            > (other.closingBalance, other.openingBalance, other.interestAmount, other.accountName)
    }
}

extension CashAdjustment: ReconciliationRow {
    var label: String { title }
    var draft: AdjustmentDraft {
        AdjustmentDraft(id: id, title: title, direction: direction, amount: amount, note: note, sortOrder: sortOrder)
    }

    convenience init(_ draft: AdjustmentDraft, monthKey: Int) {
        self.init(
            id: draft.id, monthKey: monthKey, title: draft.title, direction: draft.direction,
            amount: draft.amount, sortOrder: draft.sortOrder, note: draft.note
        )
    }

    func update(from draft: AdjustmentDraft) {
        title = draft.title
        direction = draft.direction
        amount = draft.amount
        sortOrder = draft.sortOrder
        note = draft.note
    }

    /// Nothing to mark: a carried-over adjustment has a 0 amount.
    func markPrefilled() {}

    /// The row stores no edit time, so the larger amount wins; a carried-over 0 always loses.
    func supersedes(_ other: CashAdjustment) -> Bool {
        (amount, direction.rawValue, title) > (other.amount, other.direction.rawValue, other.title)
    }
}
