import SwiftUI
import SwiftData

struct MonthlyReconciliationView: View {
    let month: Int

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \SavedEntry.date, order: .reverse) private var entries: [SavedEntry]

    @State private var draft = ReconciliationDraft()
    /// The month as last read from the store; a save writes only what differs from it.
    @State private var loadedDraft = ReconciliationDraft()
    @State private var didLoad = false
    @State private var loadFailed = false
    @State private var activeSheet: ActiveSheet?
    @State private var resultMessage: String?

    /// Active sheet destination for editing reconciliation items.
    private enum ActiveSheet: Identifiable {
        case account(BalanceDraft?)
        case income(IncomeItemDraft?)
        case savings(SavingsItemDraft?)
        case card(CardUsageItemDraft?)
        case adjustment(AdjustmentDraft?)

        var id: String {
            switch self {
            case .account(let item): "account-\(item?.id.uuidString ?? "new")"
            case .income(let item): "income-\(item?.id.uuidString ?? "new")"
            case .savings(let item): "savings-\(item?.id.uuidString ?? "new")"
            case .card(let item): "card-\(item?.id.uuidString ?? "new")"
            case .adjustment(let item): "adjustment-\(item?.id.uuidString ?? "new")"
            }
        }
    }

    private var summary: ReconciliationSummary {
        draft.summary(entries: entries, month: month)
    }

    private var periodStatus: ReconciliationPeriodStatus {
        ReconciliationSummary.periodStatus(month: month, today: Date())
    }

    var body: some View {
        Group {
            if loadFailed {
                loadFailedView
            } else {
                List {
                    summarySection
                    itemSection("계좌별 잔액", \.balances, addTitle: "계좌 추가", sheet: ActiveSheet.account, row: accountRow)
                    itemSection(
                        "수입", \.incomes, addTitle: "수입 추가",
                        footer: "월급·보너스처럼 이번 달에 들어온 돈을 항목별로 입력하세요.",
                        sheet: ActiveSheet.income
                    ) { itemRow(title: $0.title, amount: $0.amount) }
                    itemSection(
                        "저축", \.savings, addTitle: "저축 항목 추가",
                        footer: "적금·펀드처럼 이번 달에 모은 돈을 항목별로 입력하세요.",
                        sheet: ActiveSheet.savings
                    ) { itemRow(title: $0.title, amount: $0.amount) }
                    itemSection(
                        "카드 사용액", \.cards, addTitle: "카드 추가",
                        footer: "카드별 이번 달 사용액과, 이번 달에 빠져나간 전월 사용액을 입력하세요.",
                        sheet: ActiveSheet.card, row: cardRow
                    )
                    itemSection(
                        "자금변동", \.adjustments, addTitle: "자금변동 추가",
                        footer: "환급이나 가족 송금처럼 이번 달 지출 기록과 직접 맞추면 안 되는 잔액 변화를 입력하세요. 전월 카드대금은 카드 항목에 입력하세요.",
                        sheet: ActiveSheet.adjustment, row: adjustmentRow
                    )
                }
                .contentMargins(.bottom, 24, for: .scrollContent)
            }
        }
        .navigationTitle("월 정산")
        .navigationSubtitle(MonthKey.label(month))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard !didLoad else { return }
            load()
        }
        .sheet(item: $activeSheet) { sheet in
            NavigationStack {
                editor(for: sheet)
            }
            .presentationDetents([.medium, .large])
        }
        .messageAlert("월 정산", message: $resultMessage)
    }

    // MARK: - Sheet Routing

    @ViewBuilder
    private func editor(for sheet: ActiveSheet) -> some View {
        switch sheet {
        case .account(let existing):
            ReconciliationAccountEditor(initial: existing) { name, opening, closing, interest in
                var balance = existing ?? BalanceDraft(accountName: name)
                balance.accountName = name
                balance.opening = opening
                balance.closing = closing
                balance.interest = interest
                draft.balances.upsert(balance)
                save()
            }
        case .income(let existing):
            ReconciliationItemEditor(
                navTitle: existing == nil ? "수입 추가" : "수입 수정",
                titlePlaceholder: "항목",
                initialTitle: existing?.title ?? "",
                initialAmount: existing?.amount ?? 0
            ) { title, amount in
                var income = existing ?? IncomeItemDraft(title: title, amount: amount)
                income.title = title
                income.amount = amount
                draft.incomes.upsert(income)
                save()
            }
        case .savings(let existing):
            ReconciliationItemEditor(
                navTitle: existing == nil ? "저축 항목 추가" : "저축 항목 수정",
                titlePlaceholder: "항목",
                initialTitle: existing?.title ?? "",
                initialAmount: existing?.amount ?? 0
            ) { title, amount in
                var saving = existing ?? SavingsItemDraft(title: title, amount: amount)
                saving.title = title
                saving.amount = amount
                draft.savings.upsert(saving)
                save()
            }
        case .card(let existing):
            ReconciliationCardEditor(initial: existing) { title, amount, previousAmount in
                var card = existing ?? CardUsageItemDraft(title: title, amount: amount)
                card.title = title
                card.amount = amount
                card.previousAmount = previousAmount
                draft.cards.upsert(card)
                save()
            }
        case .adjustment(let existing):
            ReconciliationAdjustmentEditor(initial: existing) { title, direction, amount in
                let title = title.isEmpty ? direction.label : title
                var adjustment = existing ?? AdjustmentDraft(title: title, direction: direction, amount: amount)
                adjustment.title = title
                adjustment.direction = direction
                adjustment.amount = amount
                draft.adjustments.upsert(adjustment)
                save()
            }
        }
    }

    // MARK: - Sections

    private var summarySection: some View {
        // Verdict status matching budget tab criteria.
        let isReconciled = summary.isReconciled(status: periodStatus)
        let verdict = summary.displayVerdict(
            status: periodStatus,
            isReconciled: isReconciled,
            revealInProgressDifference: true
        )
        // Hide prefilled spending until reconciliation has started.
        let displayedActual = isReconciled ? summary.actualSpending : 0
        return Section {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text(verdict.headline)
                        .font(.title3.weight(.semibold).monospacedDigit())
                        .foregroundStyle(verdict.tone.color)
                    Spacer()
                    Text(verdict.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                LabeledContent("실제 쓴 돈") {
                    Text("\(displayedActual.formatted(.number))원")
                        .monospacedDigit()
                }
                LabeledContent("기록한 돈") {
                    Text("\(summary.recordedSpending.formatted(.number))원")
                        .monospacedDigit()
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text("정산 결과").textCase(nil)
        }
    }

    /// Editable list of one kind of item; every change saves the month.
    private func itemSection<Item: ReconciliationItemDraft>(
        _ title: String,
        _ items: WritableKeyPath<ReconciliationDraft, [Item]>,
        addTitle: String,
        footer: String? = nil,
        sheet: @escaping (Item?) -> ActiveSheet,
        @ViewBuilder row: @escaping (Item) -> some View
    ) -> some View {
        Section {
            ForEach(draft[keyPath: items]) { item in
                Button {
                    activeSheet = sheet(item)
                } label: {
                    row(item)
                }
                .buttonStyle(.plain)
            }
            .onDelete { offsets in
                draft[keyPath: items].remove(atOffsets: offsets)
                save()
            }
            .onMove { source, destination in
                draft[keyPath: items].move(fromOffsets: source, toOffset: destination)
                save()
            }
            Button {
                activeSheet = sheet(nil)
            } label: {
                Label(addTitle, systemImage: "plus.circle")
            }
        } header: {
            Text(title).textCase(nil)
        } footer: {
            if let footer { Text(footer) }
        }
    }

    // MARK: - Rows

    private func accountRow(_ balance: BalanceDraft) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(balance.accountName.isEmpty ? "계좌" : balance.accountName)
                    .font(.headline)
                Spacer(minLength: 8)
                if balance.interest != 0 {
                    Text("이자 \(wonAmount(balance.interest))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            HStack(alignment: .top, spacing: 12) {
                balanceColumn("월초 잔액", amount: balance.opening)
                balanceColumn("월말 잔액", amount: balance.closing)
            }
        }
        .padding(.vertical, 4)
        .contentShape(.rect)
    }

    private func balanceColumn(_ label: String, amount: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(wonAmount(amount))
                .font(.callout.weight(.medium).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func itemRow(title: String, amount: Int) -> some View {
        HStack {
            Text(title.isEmpty ? "항목" : title)
            Spacer()
            Text(wonAmount(amount))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .contentShape(.rect)
    }

    private func cardRow(_ item: CardUsageItemDraft) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(item.title.isEmpty ? "카드" : item.title)
                Spacer()
                Text(wonAmount(item.amount))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if item.previousAmount != 0 {
                HStack {
                    Text("전월 사용액")
                    Spacer()
                    Text(wonAmount(item.previousAmount))
                        .monospacedDigit()
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .contentShape(.rect)
    }

    private func adjustmentRow(_ adjustment: AdjustmentDraft) -> some View {
        HStack {
            Text(adjustment.title.isEmpty ? "자금변동" : adjustment.title)
            Spacer()
            Text("\(adjustment.direction.label) \(wonAmount(adjustment.amount))")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(adjustment.direction == .deposit ? .green : .secondary)
        }
        .contentShape(.rect)
    }

    private func wonAmount(_ value: Int) -> String {
        "\(value.formatted(.number))원"
    }
}

// MARK: - Load & Save

extension MonthlyReconciliationView {
    private func save() {
        guard didLoad else { return }
        do {
            // Auto-save draft silently on each edit.
            loadedDraft = try ReconciliationStore()
                .saveEdits(draft, since: loadedDraft, month: month, in: modelContext)
            draft = loadedDraft
        } catch {
            resultMessage = error.localizedDescription
        }
    }
}

private extension MonthlyReconciliationView {
    var loadFailedView: some View {
        ContentUnavailableView {
            Label("정산을 불러오지 못했어요", systemImage: "exclamationmark.triangle")
        } description: {
            Text("저장된 정산을 덮어쓰지 않도록 편집을 막았어요.")
        } actions: {
            Button("다시 시도") { load() }
        }
    }

    /// Loads the month; a failed read blocks editing, since a save compares against what was read.
    func load() {
        do {
            loadedDraft = try ReconciliationStore().loadDraft(for: month, in: modelContext)
            draft = loadedDraft
            didLoad = true
            loadFailed = false
        } catch {
            loadFailed = true
        }
    }
}

#Preview {
    NavigationStack {
        MonthlyReconciliationView(month: 202_606)
    }
    .modelContainer(
        for: [
            SavedEntry.self,
            MonthlyReconciliation.self,
            AccountMonthlyBalance.self,
            CashAdjustment.self,
            SavingsItem.self,
            CardUsageItem.self,
            IncomeItem.self,
            AppSettings.self,
        ],
        inMemory: true
    )
}
