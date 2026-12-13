import SwiftUI
import OpenBillCore

struct BudgetsView: View {
    @Environment(AppState.self) private var state
    @ViewState private var showingNew = false

    private let columns = [GridItem(.adaptive(minimum: 260), spacing: 14)]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .bottom) {
                SectionHeader(title: "月度预算", subtitle: "按总额或支出分类控制本月开销")
                Spacer()
                Button {
                    showingNew = true
                } label: {
                    Label("设置预算", systemImage: "plus")
                }
                .buttonStyle(GhostButtonStyle())
            }

            if state.budgets.isEmpty {
                EmptyStateView(text: "本月还没有预算，先设定一个上限", symbol: "gauge.with.dots.needle.67percent")
                    .panel()
            } else {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(state.budgets) { budget in
                        BudgetCard(budget: budget) {
                            Task { await state.perform { try await state.deleteBudget(budget) } }
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showingNew) {
            NewBudgetSheet(month: state.month)
                .environment(state)
        }
    }
}

private struct BudgetCard: View {
    let budget: Budget
    let onDelete: () -> Void

    private var ratio: Double {
        guard budget.amount > 0 else { return 0 }
        return min(budget.spent.doubleValue / budget.amount.doubleValue, 1)
    }

    private var over: Bool {
        budget.spent > budget.amount
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(LocalizedStringKey(budget.categoryName))
                    .font(.system(size: 14, weight: .bold))
                Spacer()
                Text(Format.percent(budget.spent.doubleValue / max(budget.amount.doubleValue, 0.0001) * 100))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(over ? Palette.danger : Palette.secondaryText)
                Menu {
                    Button("删除预算", role: .destructive, action: onDelete)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Palette.tertiaryText)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.06))
                    Capsule()
                        .fill(over ? Palette.danger : Palette.mint)
                        .frame(width: max(4, proxy.size.width * ratio))
                }
            }
            .frame(height: 7)

            HStack {
                Text("已用 \(Format.money(budget.spent, currency: budget.currency))")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.secondaryText)
                Spacer()
                Text(Format.money(budget.amount, currency: budget.currency))
                    .font(.system(size: 12, weight: .bold))
                    .monospacedDigit()
            }
        }
        .panel(padding: 18)
    }
}

private struct NewBudgetSheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss

    let month: String

    @ViewState private var categoryID = ""
    @ViewState private var selectedMonth = ""
    @ViewState private var amount = ""
    @ViewState private var currency = "CNY"
    @ViewState private var saving = false
    @ViewState private var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            Text("设置预算")
                .font(.system(size: 19, weight: .black))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.top, 22)
                .padding(.bottom, 16)

            VStack(alignment: .leading, spacing: 14) {
                labeled("分类") {
                    Picker("", selection: $categoryID) {
                        Text("总预算").tag("")
                        ForEach(state.categories.filter { $0.kind == .expense }) { category in
                            Text(LocalizedStringKey(category.name)).tag(category.id)
                        }
                    }
                    .labelsHidden()
                }
                HStack(spacing: 14) {
                    labeled("月份") {
                        TextField("YYYY-MM", text: $selectedMonth)
                            .textFieldStyle(.plain)
                            .fieldBackground()
                    }
                    labeled("币种") {
                        CurrencyPicker(code: $currency)
                    }
                }
                labeled("预算金额") {
                    TextField("0.00", text: $amount)
                        .textFieldStyle(.plain)
                        .fieldBackground()
                        .monospacedDigit()
                }
                if let errorMessage {
                    Text(errorMessage)
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.danger)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 20)

            HStack {
                Button("取消") { dismiss() }
                    .buttonStyle(GhostButtonStyle())
                Spacer()
                Button {
                    Task { await save() }
                } label: {
                    if saving { ProgressView().controlSize(.small) } else { Text("保存") }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(saving || Decimal(string: amount) == nil)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .background(Color.white.opacity(0.025))
        }
        .frame(width: 430)
        .background(Palette.inkElevated)
        .onAppear {
            selectedMonth = month
            currency = state.baseCurrency
        }
    }

    private func labeled<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            FieldLabel(title)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func save() async {
        saving = true
        errorMessage = nil
        defer { saving = false }
        do {
            try await state.upsertBudget(BudgetDraft(
                categoryID: categoryID.isEmpty ? nil : categoryID,
                month: selectedMonth,
                amount: Decimal(string: amount) ?? 0,
                currency: currency
            ))
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
