import SwiftUI
import OpenBillCore

struct RecurringView: View {
    @Environment(AppState.self) private var state
    @ViewState private var showingNew = false
    @ViewState private var deleting: RecurringRule?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .bottom) {
                SectionHeader(title: "周期记账", subtitle: "到期自动生成待确认流水，不会直接影响余额")
                Spacer()
                Button {
                    showingNew = true
                } label: {
                    Label("新增规则", systemImage: "plus")
                }
                .buttonStyle(GhostButtonStyle())
            }

            VStack(spacing: 0) {
                if state.recurringRules.isEmpty {
                    EmptyStateView(text: "还没有周期规则", symbol: "calendar.badge.clock")
                } else {
                    ForEach(state.recurringRules) { rule in
                        HStack(spacing: 14) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(Palette.cyan.opacity(0.14))
                                    .frame(width: 34, height: 34)
                                Image(systemName: "calendar.badge.clock")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Palette.cyan)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(rule.name)
                                    .font(.system(size: 13, weight: .semibold))
                                Text("\(frequencyLabel(rule.frequency)) · 下次 \(Format.day(rule.nextDue)) · \(rule.accountName)")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Palette.secondaryText)
                            }
                            Spacer()
                            Text(Format.money(rule.amount, currency: rule.currency))
                                .font(.system(size: 13, weight: .bold))
                                .monospacedDigit()
                            Toggle("", isOn: Binding(
                                get: { rule.enabled },
                                set: { _ in
                                    Task { await state.perform { try await state.toggleRecurringRule(rule) } }
                                }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                            Menu {
                                Button("删除规则", role: .destructive) { deleting = rule }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(Palette.tertiaryText)
                            }
                            .menuStyle(.borderlessButton)
                            .fixedSize()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        if rule.id != state.recurringRules.last?.id {
                            Divider().overlay(Color.white.opacity(0.05))
                        }
                    }
                }
            }
            .panel(padding: 0)
        }
        .sheet(isPresented: $showingNew) {
            NewRecurringSheet()
                .environment(state)
        }
        .alert("删除周期规则？", isPresented: Binding(
            get: { deleting != nil },
            set: { if !$0 { deleting = nil } }
        )) {
            Button("取消", role: .cancel) { deleting = nil }
            Button("删除", role: .destructive) {
                if let rule = deleting {
                    Task { await state.perform { try await state.deleteRecurringRule(rule) } }
                }
                deleting = nil
            }
        } message: {
            Text("已经生成的待确认流水不会被删除。")
        }
    }

    private func frequencyLabel(_ frequency: RecurringFrequency) -> String {
        switch frequency {
        case .daily: return AppLocalization.string("每天")
        case .weekly: return AppLocalization.string("每周")
        case .monthly: return AppLocalization.string("每月")
        case .quarterly: return AppLocalization.string("每季度")
        case .yearly: return AppLocalization.string("每年")
        }
    }
}

private struct NewRecurringSheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss

    @ViewState private var name = ""
    @ViewState private var kind: TransactionKind = .expense
    @ViewState private var accountID = ""
    @ViewState private var categoryID = ""
    @ViewState private var amount = ""
    @ViewState private var frequency: RecurringFrequency = .monthly
    @ViewState private var nextDue = Date()
    @ViewState private var note = ""
    @ViewState private var saving = false
    @ViewState private var errorMessage: String?

    private var account: Account? {
        state.accounts.first { $0.id == accountID }
    }

    private var categories: [LedgerCategory] {
        state.categories.filter { $0.kind == (kind == .income ? .income : .expense) }
    }

    var body: some View {
        VStack(spacing: 0) {
            Text("新增周期规则")
                .font(.system(size: 19, weight: .black))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.top, 22)
                .padding(.bottom, 16)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    labeled("规则名称") {
                        TextField("例如：房租", text: $name)
                            .textFieldStyle(.plain)
                            .fieldBackground()
                    }
                    labeled("类型") {
                        Picker("", selection: $kind) {
                            Text("支出").tag(TransactionKind.expense)
                            Text("收入").tag(TransactionKind.income)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .onChange(of: kind) { _, _ in
                            categoryID = categories.first?.id ?? ""
                        }
                    }
                    HStack(spacing: 14) {
                        labeled("账户") {
                            Picker("", selection: $accountID) {
                                ForEach(state.accounts.filter { !$0.archived }) { account in
                                    Text(account.name).tag(account.id)
                                }
                            }
                            .labelsHidden()
                        }
                        labeled("分类") {
                            Picker("", selection: $categoryID) {
                                ForEach(categories) { category in
                                    Text(LocalizedStringKey(category.name)).tag(category.id)
                                }
                            }
                            .labelsHidden()
                        }
                    }
                    HStack(spacing: 14) {
                        labeled(amountLabel(account?.currency)) {
                            TextField("0.00", text: $amount)
                                .textFieldStyle(.plain)
                                .fieldBackground()
                                .monospacedDigit()
                        }
                        labeled("频率") {
                            Picker("", selection: $frequency) {
                                Text("每天").tag(RecurringFrequency.daily)
                                Text("每周").tag(RecurringFrequency.weekly)
                                Text("每月").tag(RecurringFrequency.monthly)
                                Text("每季度").tag(RecurringFrequency.quarterly)
                                Text("每年").tag(RecurringFrequency.yearly)
                            }
                            .labelsHidden()
                        }
                    }
                    labeled("下次日期") {
                        DatePicker("", selection: $nextDue, displayedComponents: .date)
                            .labelsHidden()
                            .datePickerStyle(.field)
                    }
                    labeled("备注") {
                        TextField("可选", text: $note)
                            .textFieldStyle(.plain)
                            .fieldBackground()
                    }
                    if let errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 12))
                            .foregroundStyle(Palette.danger)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 20)
            }
            .frame(maxHeight: 440)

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
                .disabled(saving || name.isEmpty || account == nil || Decimal(string: amount) == nil)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .background(Color.white.opacity(0.025))
        }
        .frame(width: 480)
        .background(Palette.inkElevated)
        .onAppear {
            accountID = state.accounts.first { !$0.archived }?.id ?? ""
            categoryID = categories.first?.id ?? ""
        }
    }

    private func amountLabel(_ currency: String?) -> String {
        guard let currency, !currency.isEmpty else { return AppLocalization.string("金额") }
        return AppLocalization.format("金额 %@", currency)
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
        guard let account else { return }
        do {
            try await state.createRecurringRule(RecurringDraft(
                name: name,
                kind: kind,
                accountID: account.id,
                categoryID: categoryID.isEmpty ? nil : categoryID,
                amount: Decimal(string: amount) ?? 0,
                currency: account.currency,
                frequency: frequency,
                nextDue: nextDue,
                note: note
            ))
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
