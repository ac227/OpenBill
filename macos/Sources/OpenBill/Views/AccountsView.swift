import SwiftUI
import OpenBillCore

struct AccountsView: View {
    @Environment(AppState.self) private var state
    @ViewState private var editor: AccountEditorMode?
    @ViewState private var deleting: Account?

    private let columns = [GridItem(.adaptive(minimum: 240), spacing: 14)]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .bottom) {
                SectionHeader(title: "资金账户", subtitle: "余额由期初值和已确认流水自动计算")
                Spacer()
                Button {
                    editor = .new
                } label: {
                    Label("新增账户", systemImage: "plus")
                }
                .buttonStyle(GhostButtonStyle())
            }

            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(state.accounts) { account in
                    AccountCard(account: account) {
                        editor = .edit(account)
                    } onDelete: {
                        deleting = account
                    }
                }
            }

            if state.accounts.isEmpty {
                EmptyStateView(text: "还没有账户，先添加一个", symbol: "creditcard")
                    .panel()
            }
        }
        .sheet(item: $editor) { mode in
            AccountEditor(mode: mode)
                .environment(state)
        }
        .alert("删除账户？", isPresented: Binding(
            get: { deleting != nil },
            set: { if !$0 { deleting = nil } }
        )) {
            Button("取消", role: .cancel) { deleting = nil }
            Button("删除", role: .destructive) {
                if let account = deleting {
                    Task { await state.perform { try await state.deleteAccount(account) } }
                }
                deleting = nil
            }
        } message: {
            Text("只能删除没有流水和周期规则的账户；否则请先归档。")
        }
    }
}

private enum AccountEditorMode: Identifiable {
    case new
    case edit(Account)

    var id: String {
        switch self {
        case .new: return "new"
        case .edit(let account): return account.id
        }
    }
}

private struct AccountCard: View {
    let account: Account
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(hex: account.color).opacity(0.18))
                        .frame(width: 38, height: 38)
                    Image(systemName: symbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color(hex: account.color))
                }
                Spacer()
                if account.archived {
                    Text("已归档")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Palette.secondaryText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.white.opacity(0.06)))
                }
                Menu {
                    Button("编辑", action: onEdit)
                    Button("删除…", role: .destructive, action: onDelete)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Palette.secondaryText)
                        .frame(width: 24, height: 24)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            Text(account.name)
                .font(.system(size: 12))
                .foregroundStyle(Palette.secondaryText)
                .padding(.top, 20)
            Text(Format.money(account.balance, currency: account.currency))
                .font(.system(size: 23, weight: .black))
                .monospacedDigit()
                .padding(.top, 2)
            Text(LocalizedStringKey(typeLabel))
                .font(.system(size: 10, weight: .semibold))
                .tracking(1)
                .foregroundStyle(Palette.tertiaryText)
                .textCase(.uppercase)
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel(padding: 18)
        .opacity(account.archived ? 0.55 : 1)
        .contentShape(Rectangle())
        .onTapGesture(perform: onEdit)
    }

    private var symbol: String {
        switch account.type {
        case .cash: return "banknote"
        case .bank: return "building.columns"
        case .ewallet: return "wallet.pass"
        case .uCard: return "creditcard"
        case .virtualCard: return "rectangle.on.rectangle"
        case .other: return "square.stack"
        }
    }

    private var typeLabel: String {
        switch account.type {
        case .cash: return "现金"
        case .bank: return "银行卡"
        case .ewallet: return "电子钱包"
        case .uCard: return "U 卡"
        case .virtualCard: return "虚拟卡"
        case .other: return "其他"
        }
    }
}

private struct AccountEditor: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss

    let mode: AccountEditorMode

    @ViewState private var name = ""
    @ViewState private var type: AccountType = .bank
    @ViewState private var currency = "CNY"
    @ViewState private var initialBalance = "0"
    @ViewState private var color = "#38bdf8"
    @ViewState private var archived = false
    @ViewState private var saving = false
    @ViewState private var errorMessage: String?

    private let swatches = ["#38bdf8", "#6de5d3", "#b9f84a", "#fdb874", "#f87171", "#c084fc", "#e2e8f0"]

    var body: some View {
        VStack(spacing: 0) {
            Text(LocalizedStringKey(isNew ? "新增账户" : "编辑账户"))
                .font(.system(size: 19, weight: .black))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.top, 22)
                .padding(.bottom, 16)

            VStack(alignment: .leading, spacing: 14) {
                labeled("账户名称") {
                    TextField("例如：招商银行储蓄卡", text: $name)
                        .textFieldStyle(.plain)
                        .fieldBackground()
                }
                HStack(spacing: 14) {
                    labeled("账户类型") {
                        Picker("", selection: $type) {
                            Text("现金").tag(AccountType.cash)
                            Text("银行卡").tag(AccountType.bank)
                            Text("电子钱包").tag(AccountType.ewallet)
                            Text("U 卡").tag(AccountType.uCard)
                            Text("虚拟卡").tag(AccountType.virtualCard)
                            Text("其他").tag(AccountType.other)
                        }
                        .labelsHidden()
                    }
                    labeled("币种") {
                        CurrencyPicker(code: $currency)
                    }
                }
                labeled("期初余额") {
                    TextField("0.00", text: $initialBalance)
                        .textFieldStyle(.plain)
                        .fieldBackground()
                        .monospacedDigit()
                }
                labeled("颜色") {
                    HStack(spacing: 8) {
                        ForEach(swatches, id: \.self) { hex in
                            Button {
                                color = hex
                            } label: {
                                Circle()
                                    .fill(Color(hex: hex))
                                    .frame(width: 22, height: 22)
                                    .overlay(
                                        Circle().strokeBorder(Color.white.opacity(color == hex ? 0.9 : 0), lineWidth: 2)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if !isNew {
                    Toggle("归档此账户（不再出现在记账选项中）", isOn: $archived)
                        .toggleStyle(.switch)
                        .font(.system(size: 12))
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
                .disabled(saving || name.trimmingCharacters(in: .whitespaces).isEmpty)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .background(Color.white.opacity(0.025))
        }
        .frame(width: 470)
        .background(Palette.inkElevated)
        .onAppear(perform: prepare)
    }

    private var isNew: Bool {
        if case .new = mode { return true }
        return false
    }

    private func prepare() {
        guard case .edit(let account) = mode else { return }
        name = account.name
        type = account.type
        currency = account.currency
        initialBalance = Format.plain(account.initialBalance)
        color = account.color
        archived = account.archived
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
        let draft = AccountDraft(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            type: type,
            currency: currency.uppercased(),
            initialBalance: Decimal(string: initialBalance) ?? 0,
            color: color,
            archived: archived
        )
        do {
            switch mode {
            case .new:
                try await state.createAccount(draft)
            case .edit(let account):
                try await state.updateAccount(account, draft: draft)
            }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
