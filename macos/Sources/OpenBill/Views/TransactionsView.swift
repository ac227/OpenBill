import SwiftUI
import OpenBillCore

struct TransactionsView: View {
    @Environment(AppState.self) private var state

    @ViewState private var kind: TransactionKind?
    @ViewState private var status: TransactionStatus?
    @ViewState private var accountID: String?
    @ViewState private var search = ""

    private var filtered: [TransactionItem] {
        state.transactions.filter { transaction in
            if let kind, transaction.kind != kind { return false }
            if let status, transaction.status != status { return false }
            if let accountID, transaction.accountID != accountID, transaction.destinationAccountID != accountID { return false }
            let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
            if !query.isEmpty {
                let haystack = [transaction.note, transaction.categoryName, transaction.accountName, transaction.destinationAccountName].joined(separator: " ")
                if !haystack.localizedCaseInsensitiveContains(query) { return false }
            }
            return true
        }
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                kindFilter
                statusFilter
                accountFilter
                Spacer()
                searchField
            }

            VStack(spacing: 0) {
                HStack {
                    Text("全部流水")
                        .font(.system(size: 15, weight: .bold))
                    Text("\(String(filtered.count)) 条")
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.secondaryText)
                    Spacer()
                    if kind != nil || status != nil || accountID != nil || !search.isEmpty {
                        Button("清除筛选") {
                            kind = nil
                            status = nil
                            accountID = nil
                            search = ""
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Palette.mint)
                    }
                }
                .padding(18)
                Divider().overlay(Color.white.opacity(0.06))

                if filtered.isEmpty {
                    EmptyStateView(text: "没有符合条件的流水", symbol: "line.3.horizontal.decrease.circle")
                } else {
                    VStack(spacing: 0) {
                        ForEach(filtered) { transaction in
                            TransactionRow(transaction: transaction) {
                                state.selectedTransaction = transaction
                            }
                            if transaction.id != filtered.last?.id {
                                Divider().overlay(Color.white.opacity(0.05))
                            }
                        }
                    }
                }
            }
            .panel(padding: 0)
        }
    }

    private var kindFilter: some View {
        Menu {
            Button("全部类型") { kind = nil }
            Divider()
            ForEach(TransactionKind.allCases, id: \.self) { value in
                Button(label(for: value)) { kind = value }
            }
        } label: {
            filterLabel(kind.map(label(for:)) ?? "全部类型", active: kind != nil)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    private var statusFilter: some View {
        Menu {
            Button("全部状态") { status = nil }
            Divider()
            Button("已入账") { status = .confirmed }
            Button("待确认") { status = .pending }
        } label: {
            filterLabel(status.map { $0 == .confirmed ? "已入账" : "待确认" } ?? "全部状态", active: status != nil)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    private var accountFilter: some View {
        Menu {
            Button("全部账户") { accountID = nil }
            Divider()
            ForEach(state.accounts) { account in
                Button(account.name) { accountID = account.id }
            }
        } label: {
            filterLabel(accountID.flatMap { id in state.accounts.first { $0.id == id }?.name } ?? "全部账户", active: accountID != nil)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundStyle(Palette.tertiaryText)
            TextField("搜索备注、分类、账户", text: $search)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .frame(width: 180)
        }
        .fieldBackground()
    }

    private func filterLabel(_ text: String, active: Bool) -> some View {
        HStack(spacing: 5) {
            Text(LocalizedStringKey(text)).font(.system(size: 12, weight: .medium))
            Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
        }
        .foregroundStyle(active ? Palette.mint : Color.white.opacity(0.7))
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.white.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(active ? Palette.mint.opacity(0.35) : Color.white.opacity(0.08), lineWidth: 1)
        )
    }

    private func label(for kind: TransactionKind) -> String {
        switch kind {
        case .income: return AppLocalization.string("收入")
        case .expense: return AppLocalization.string("支出")
        case .transfer: return AppLocalization.string("转账")
        }
    }
}
