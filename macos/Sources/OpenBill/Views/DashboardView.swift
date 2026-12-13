import Charts
import OpenBillCore
import SwiftUI

struct DashboardView: View {
    @Environment(AppState.self) private var state

    private var listSeparator: String {
        state.displayLocale.identifier.hasPrefix("zh") ? "、" : ", "
    }

    var body: some View {
        VStack(spacing: 16) {
            if !state.dashboard.missingRates.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Palette.orange)
                    Text("缺少 \(state.dashboard.missingRates.map { CurrencyCatalog.displayName(for: $0, locale: state.displayLocale) }.joined(separator: listSeparator)) → \(CurrencyCatalog.displayName(for: state.dashboard.currency, locale: state.displayLocale)) 的汇率，相关流水暂未计入汇总。")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(red: 1, green: 0.9, blue: 0.7))
                    Spacer()
                    Button("去设置") {
                        state.page = .settings
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Palette.mint)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Palette.orange.opacity(0.10))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Palette.orange.opacity(0.22), lineWidth: 1)
                )
            }

            HStack(spacing: 14) {
                StatCard(
                    title: "收入",
                    value: Format.money(state.dashboard.income, currency: state.dashboard.currency),
                    symbol: "arrow.down.left",
                    tint: Palette.mint
                )
                StatCard(
                    title: "支出",
                    value: Format.money(state.dashboard.expense, currency: state.dashboard.currency),
                    symbol: "arrow.up.right",
                    tint: Palette.orange
                )
                StatCard(
                    title: "本月结余",
                    value: Format.money(state.dashboard.net, currency: state.dashboard.currency),
                    symbol: "chart.bar.xaxis",
                    tint: Palette.cyan
                )
            }

            HStack(alignment: .top, spacing: 16) {
                VStack(spacing: 0) {
                    HStack {
                        Text("最近流水")
                            .font(.system(size: 15, weight: .bold))
                        Spacer()
                        Button("+ 记一笔") {
                            state.showEntry = true
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.mint)
                    }
                    .padding(18)
                    Divider().overlay(Color.white.opacity(0.06))

                    if state.transactions.isEmpty {
                        EmptyStateView(text: "还没有流水，记下第一笔吧", symbol: "list.bullet.rectangle")
                    } else {
                        VStack(spacing: 0) {
                            ForEach(state.transactions.prefix(7)) { transaction in
                                TransactionRow(transaction: transaction) {
                                    state.selectedTransaction = transaction
                                }
                                if transaction.id != state.transactions.prefix(7).last?.id {
                                    Divider().overlay(Color.white.opacity(0.05))
                                }
                            }
                        }
                    }
                }
                .panel(padding: 0)

                VStack(spacing: 16) {
                    AccountDistributionPanel()
                    CategorySpendPanel()
                }
                .frame(width: 300)
            }
        }
    }
}

private struct StatCard: View {
    let title: String
    let value: String
    let symbol: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(tint)
                    .frame(width: 38, height: 38)
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Palette.ink)
            }
            Spacer(minLength: 4)
            Text(LocalizedStringKey(title))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Palette.secondaryText)
            Text(value)
                .font(.system(size: 25, weight: .black))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 120)
        .panel(padding: 18)
    }
}

private struct AccountDistributionPanel: View {
    @Environment(AppState.self) private var state

    private var maxBalance: Double {
        max(state.accounts.map { abs($0.balance.doubleValue) }.max() ?? 1, 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("账户分布")
                    .font(.system(size: 15, weight: .bold))
                Spacer()
                Image(systemName: "creditcard")
                    .foregroundStyle(Palette.tertiaryText)
            }
            if state.accounts.isEmpty {
                EmptyStateView(text: "暂无账户", symbol: "creditcard")
            } else {
                ForEach(state.accounts.filter { !$0.archived }.prefix(5)) { account in
                    VStack(spacing: 6) {
                        HStack {
                            Text(account.name)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.62))
                            Spacer()
                            Text(Format.money(account.balance, currency: account.currency))
                                .font(.system(size: 12, weight: .bold))
                                .monospacedDigit()
                        }
                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.06))
                                Capsule()
                                    .fill(Color(hex: account.color))
                                    .frame(width: max(4, proxy.size.width * min(abs(account.balance.doubleValue) / maxBalance, 1)))
                            }
                        }
                        .frame(height: 5)
                    }
                }
            }
        }
        .panel(padding: 18)
    }
}

private struct CategorySpendPanel: View {
    @Environment(AppState.self) private var state

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("支出分类")
                .font(.system(size: 15, weight: .bold))
            if state.dashboard.categories.isEmpty {
                EmptyStateView(text: "本月还没有支出", symbol: "chart.bar")
            } else {
                Chart(Array(state.dashboard.categories.prefix(6)), id: \.name) { category in
                    BarMark(
                        x: .value(AppLocalization.string("金额"), category.amount.doubleValue),
                        y: .value(AppLocalization.string("分类"), AppLocalization.string(category.name))
                    )
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Palette.mint, Palette.cyan],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .cornerRadius(4)
                }
                .chartXAxis(.hidden)
                .chartYAxis {
                    AxisMarks { _ in
                        AxisValueLabel()
                            .foregroundStyle(Palette.secondaryText)
                            .font(.system(size: 11))
                    }
                }
                .frame(height: 150)
            }
        }
        .panel(padding: 18)
    }
}

extension Decimal {
    var doubleValue: Double {
        NSDecimalNumber(decimal: self).doubleValue
    }
}
