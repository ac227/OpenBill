import AppKit
import OpenBillCore
import SwiftUI
import UniformTypeIdentifiers

struct EntrySheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss

    @ViewState private var kind: TransactionKind = .expense
    @ViewState private var accountID = ""
    @ViewState private var destinationAccountID = ""
    @ViewState private var categoryID = ""
    @ViewState private var amountText = ""
    @ViewState private var destinationAmountText = ""
    @ViewState private var exchangeRateText = ""
    @ViewState private var feeText = "0"
    @ViewState private var occurredAt = Date()
    @ViewState private var paymentMethod = ""
    @ViewState private var note = ""
    @ViewState private var receiptPath: String?
    @ViewState private var receiptPreview: NSImage?
    @ViewState private var importingReceipt = false
    @ViewState private var saving = false
    @ViewState private var errorMessage: String?

    private var availableAccounts: [Account] {
        state.accounts.filter { !$0.archived }
    }

    private var selectedAccount: Account? {
        availableAccounts.first { $0.id == accountID }
    }

    private var destinationAccount: Account? {
        availableAccounts.first { $0.id == destinationAccountID }
    }

    private var categoriesForKind: [LedgerCategory] {
        state.categories.filter { $0.kind == (kind == .income ? .income : .expense) }
    }

    private var amount: Decimal? {
        Self.parse(amountText)
    }

    private var destinationAmount: Decimal? {
        Self.parse(destinationAmountText)
    }

    private var feeAmount: Decimal {
        Self.parse(feeText) ?? 0
    }

    private var exchangeRate: Decimal {
        Self.parse(exchangeRateText) ?? 0
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("记一笔")
                    .font(.system(size: 20, weight: .black))
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Color.white.opacity(0.06)))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Palette.secondaryText)
            }
            .padding(.horizontal, 24)
            .padding(.top, 22)
            .padding(.bottom, 16)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    kindPicker

                    Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 14) {
                        GridRow {
                            field("账户") {
                                Picker("", selection: $accountID) {
                                    ForEach(availableAccounts) { account in
                                        Text("\(account.name) (\(account.currency))").tag(account.id)
                                    }
                                }
                                .labelsHidden()
                            }
                            if kind == .transfer {
                                field("转入账户") {
                                    Picker("", selection: $destinationAccountID) {
                                        ForEach(availableAccounts.filter { $0.id != accountID }) { account in
                                            Text("\(account.name) (\(account.currency))").tag(account.id)
                                        }
                                    }
                                    .labelsHidden()
                                }
                            } else {
                                field("分类") {
                                    Picker("", selection: $categoryID) {
                                        ForEach(categoriesForKind) { category in
                                            Text(LocalizedStringKey(category.name)).tag(category.id)
                                        }
                                    }
                                    .labelsHidden()
                                }
                            }
                        }

                        GridRow {
                            field(kind == .transfer
                                ? amountLabel("转出金额", currency: selectedAccount?.currency)
                                : amountLabel("金额", currency: selectedAccount?.currency)) {
                                amountField($amountText)
                            }
                            if kind == .transfer {
                                field(amountLabel("实际到账金额", currency: destinationAccount?.currency)) {
                                    amountField($destinationAmountText)
                                }
                            } else {
                                field("日期与时间") {
                                    datePicker
                                }
                            }
                        }

                        if kind == .transfer {
                            GridRow {
                                field("参考汇率（选填）") {
                                    amountField($exchangeRateText, placeholder: "1 \(selectedAccount?.currency ?? "") = ?")
                                }
                                field(amountLabel("手续费/损耗", currency: selectedAccount?.currency)) {
                                    amountField($feeText)
                                }
                            }
                            GridRow {
                                field("日期与时间") {
                                    datePicker
                                }
                                Color.clear.frame(height: 1)
                            }
                        }

                        GridRow {
                            field("支付方式") {
                                TextField("如：微信、支付宝、银行卡（可留空）", text: $paymentMethod)
                                    .textFieldStyle(.plain)
                                    .fieldBackground()
                            }
                            Color.clear.frame(height: 1)
                        }

                        GridRow {
                            field("备注") {
                                TextField("用途、商家或说明", text: $note)
                                    .textFieldStyle(.plain)
                                    .fieldBackground()
                            }
                            Color.clear.frame(height: 1)
                        }

                        GridRow {
                            field("图片凭证") {
                                receiptPicker
                            }
                            Color.clear.frame(height: 1)
                        }
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Palette.danger)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 20)
            }
            .frame(maxHeight: 560)

            HStack {
                Button("取消") {
                    dismiss()
                }
                .buttonStyle(GhostButtonStyle())
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button {
                    Task { await save() }
                } label: {
                    if saving {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("保存")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(saving || !canSave)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .background(Color.white.opacity(0.025))
        }
        .frame(width: 660)
        .background(Palette.inkElevated)
        .onAppear(perform: prepare)
        .onChange(of: kind) { _, _ in
            if kind != .transfer {
                categoryID = categoriesForKind.first?.id ?? ""
            }
        }
        .onChange(of: accountID) { _, newValue in
            if kind == .transfer, destinationAccountID == newValue {
                destinationAccountID = availableAccounts.first { $0.id != newValue }?.id ?? ""
            }
        }
        .fileImporter(
            isPresented: $importingReceipt,
            allowedContentTypes: [.image],
            allowsMultipleSelection: false
        ) { result in
            handleReceipt(result)
        }
    }

    // MARK: - Pieces

    private var kindPicker: some View {
        HStack(spacing: 2) {
            ForEach(TransactionKind.allCases, id: \.self) { value in
                Button {
                    kind = value
                } label: {
                    Text(label(for: value))
                        .font(.system(size: 13, weight: kind == value ? .bold : .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(kind == value ? Palette.mint : .clear)
                        )
                        .foregroundStyle(kind == value ? Palette.ink : Palette.secondaryText)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.white.opacity(0.05))
        )
    }

    private func amountLabel(_ key: String, currency: String?) -> String {
        guard let currency, !currency.isEmpty else { return AppLocalization.string(key) }
        return AppLocalization.format("\(key) %@", currency)
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            FieldLabel(label)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func amountField(_ binding: Binding<String>, placeholder: String = "0.00") -> some View {
        TextField(placeholder, text: binding)
            .textFieldStyle(.plain)
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .fieldBackground()
    }

    private var datePicker: some View {
        DatePicker("", selection: $occurredAt, displayedComponents: [.date, .hourAndMinute])
            .labelsHidden()
            .datePickerStyle(.field)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var receiptPicker: some View {
        HStack(spacing: 12) {
            Button {
                importingReceipt = true
            } label: {
                Label(receiptPath == nil ? "选择图片" : "更换图片", systemImage: "photo")
            }
            .buttonStyle(GhostButtonStyle())

            if let preview = receiptPreview {
                Image(nsImage: preview)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 46, height: 46)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                Button {
                    receiptPath = nil
                    receiptPreview = nil
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Palette.danger)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Actions

    private func prepare() {
        if accountID.isEmpty {
            accountID = availableAccounts.first?.id ?? ""
        }
        if destinationAccountID.isEmpty {
            destinationAccountID = availableAccounts.first { $0.id != accountID }?.id ?? ""
        }
        if categoryID.isEmpty {
            categoryID = categoriesForKind.first?.id ?? ""
        }
    }

    private var canSave: Bool {
        guard selectedAccount != nil, amount != nil, (amount ?? 0) > 0 else { return false }
        if kind == .transfer {
            return destinationAccount != nil
                && destinationAccountID != accountID
                && (destinationAmount ?? 0) > 0
        }
        return !categoryID.isEmpty
    }

    private func save() async {
        guard let account = selectedAccount, let amount else { return }
        saving = true
        errorMessage = nil
        defer { saving = false }

        let input = NewTransaction(
            kind: kind,
            status: .confirmed,
            accountID: account.id,
            destinationAccountID: kind == .transfer ? destinationAccountID : nil,
            categoryID: kind == .transfer ? nil : categoryID,
            amount: amount,
            destinationAmount: kind == .transfer ? (destinationAmount ?? 0) : 0,
            currency: account.currency,
            destinationCurrency: kind == .transfer ? (destinationAccount?.currency ?? "") : "",
            exchangeRate: kind == .transfer ? exchangeRate : 0,
            occurredAt: occurredAt,
            note: note,
            receiptPath: receiptPath,
            feeAmount: kind == .transfer ? feeAmount : 0,
            paymentMethod: paymentMethod.trimmingCharacters(in: .whitespacesAndNewlines)
        )

        do {
            try await state.createTransaction(input)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func handleReceipt(_ result: Result<[URL], Error>) {
        do {
            guard let url = try result.get().first else { return }
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            guard let receipts = state.receipts else { return }
            receiptPath = try receipts.save(copying: url)
            receiptPreview = NSImage(contentsOf: url)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func label(for kind: TransactionKind) -> String {
        switch kind {
        case .expense: return AppLocalization.string("支出")
        case .income: return AppLocalization.string("收入")
        case .transfer: return AppLocalization.string("转账")
        }
    }

    private static func parse(_ text: String) -> Decimal? {
        let normalized = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard !normalized.isEmpty else { return nil }
        return Decimal(string: normalized)
    }
}
