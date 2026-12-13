import SwiftUI
import OpenBillCore

struct DebtsView: View {
    @Environment(AppState.self) private var state
    @ViewState private var showingNew = false
    @ViewState private var paying: Debt?
    @ViewState private var deleting: Debt?

    private let columns = [GridItem(.adaptive(minimum: 270), spacing: 14)]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .bottom) {
                SectionHeader(title: "借入与借出", subtitle: "跟踪应收、应付及还款进度")
                Spacer()
                Button {
                    showingNew = true
                } label: {
                    Label("新增借贷", systemImage: "plus")
                }
                .buttonStyle(GhostButtonStyle())
            }

            if state.debts.isEmpty {
                EmptyStateView(text: "还没有借贷记录", symbol: "hand.coins")
                    .panel()
            } else {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(state.debts) { debt in
                        DebtCard(debt: debt) {
                            paying = debt
                        } onDelete: {
                            deleting = debt
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showingNew) {
            NewDebtSheet()
                .environment(state)
        }
        .sheet(item: $paying) { debt in
            NewPaymentSheet(debt: debt)
                .environment(state)
        }
        .alert("删除这笔借贷？", isPresented: Binding(
            get: { deleting != nil },
            set: { if !$0 { deleting = nil } }
        )) {
            Button("取消", role: .cancel) { deleting = nil }
            Button("删除", role: .destructive) {
                if let debt = deleting {
                    Task { await state.perform { try await state.deleteDebt(debt) } }
                }
                deleting = nil
            }
        } message: {
            Text("对应的还款记录也会一并删除。")
        }
    }
}

private struct DebtCard: View {
    let debt: Debt
    let onPay: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(LocalizedStringKey(debt.kind == .lent ? "借出" : "借入"))
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(debt.kind == .lent ? Palette.cyan : Palette.orange)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill((debt.kind == .lent ? Palette.cyan : Palette.orange).opacity(0.14)))
                Spacer()
                Text("剩余")
                    .font(.system(size: 10))
                    .foregroundStyle(Palette.secondaryText)
                Menu {
                    Button("删除", role: .destructive, action: onDelete)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Palette.tertiaryText)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            Text(debt.counterparty)
                .font(.system(size: 15, weight: .bold))
                .padding(.top, 4)
            Text(Format.money(debt.remaining, currency: debt.currency))
                .font(.system(size: 24, weight: .black))
                .monospacedDigit()
            HStack {
                Text("原额 \(Format.money(debt.amount, currency: debt.currency)) · 已还 \(Format.money(debt.paid, currency: debt.currency))")
                    .font(.system(size: 10))
                    .foregroundStyle(Palette.secondaryText)
                Spacer()
                if debt.remaining > 0 {
                    Button("登记还款", action: onPay)
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Palette.mint)
                }
            }
            if let due = debt.dueAt {
                Text("到期 \(Format.day(due))")
                    .font(.system(size: 10))
                    .foregroundStyle(Palette.tertiaryText)
            }
        }
        .panel(padding: 18)
    }
}

private struct NewDebtSheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss

    @ViewState private var kind: DebtKind = .lent
    @ViewState private var counterparty = ""
    @ViewState private var amount = ""
    @ViewState private var currency = "CNY"
    @ViewState private var occurredAt = Date()
    @ViewState private var hasDueDate = false
    @ViewState private var dueAt = Date()
    @ViewState private var note = ""
    @ViewState private var saving = false
    @ViewState private var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            Text("新增借贷")
                .font(.system(size: 19, weight: .black))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.top, 22)
                .padding(.bottom, 16)

            VStack(alignment: .leading, spacing: 14) {
                labeled("类型") {
                    Picker("", selection: $kind) {
                        Text("借出").tag(DebtKind.lent)
                        Text("借入").tag(DebtKind.borrowed)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                labeled("对手方") {
                    TextField("姓名或说明", text: $counterparty)
                        .textFieldStyle(.plain)
                        .fieldBackground()
                }
                HStack(spacing: 14) {
                    labeled("金额") {
                        TextField("0.00", text: $amount)
                            .textFieldStyle(.plain)
                            .fieldBackground()
                            .monospacedDigit()
                    }
                    labeled("币种") {
                        CurrencyPicker(code: $currency)
                    }
                }
                labeled("发生日期") {
                    DatePicker("", selection: $occurredAt, displayedComponents: .date)
                        .labelsHidden()
                        .datePickerStyle(.field)
                }
                Toggle("设置到期日", isOn: $hasDueDate)
                    .toggleStyle(.switch)
                    .font(.system(size: 12))
                if hasDueDate {
                    DatePicker("", selection: $dueAt, displayedComponents: .date)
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
                .disabled(saving || counterparty.isEmpty || Decimal(string: amount) == nil)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .background(Color.white.opacity(0.025))
        }
        .frame(width: 440)
        .background(Palette.inkElevated)
        .onAppear { currency = state.baseCurrency }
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
            try await state.createDebt(DebtDraft(
                kind: kind,
                counterparty: counterparty,
                amount: Decimal(string: amount) ?? 0,
                currency: currency,
                occurredAt: occurredAt,
                dueAt: hasDueDate ? dueAt : nil,
                note: note
            ))
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct NewPaymentSheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss

    let debt: Debt

    @ViewState private var amount = ""
    @ViewState private var paidAt = Date()
    @ViewState private var note = ""
    @ViewState private var saving = false
    @ViewState private var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            Text("登记还款 · \(debt.counterparty)")
                .font(.system(size: 19, weight: .black))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.top, 22)
                .padding(.bottom, 16)

            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        FieldLabel("还款金额")
                        TextField("0.00", text: $amount)
                            .textFieldStyle(.plain)
                            .fieldBackground()
                            .monospacedDigit()
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        FieldLabel("还款日期")
                        DatePicker("", selection: $paidAt, displayedComponents: .date)
                            .labelsHidden()
                            .datePickerStyle(.field)
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    FieldLabel("备注")
                    TextField("可选", text: $note)
                        .textFieldStyle(.plain)
                        .fieldBackground()
                }
                Text("剩余 \(Format.money(debt.remaining, currency: debt.currency))")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.secondaryText)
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
        .onAppear { amount = Format.plain(debt.remaining) }
    }

    private func save() async {
        saving = true
        errorMessage = nil
        defer { saving = false }
        do {
            try await state.createDebtPayment(debt, draft: DebtPaymentDraft(
                amount: Decimal(string: amount) ?? 0,
                paidAt: paidAt,
                note: note
            ))
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
