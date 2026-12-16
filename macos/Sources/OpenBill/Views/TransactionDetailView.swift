import AppKit
import OpenBillCore
import SwiftUI

struct TransactionDetailView: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss

    let transaction: TransactionItem

    @ViewState private var busy = false
    @ViewState private var errorMessage: String?
    @ViewState private var confirmDelete = false
    @ViewState private var paymentMethod = ""
    @ViewState private var savedPaymentMethod = ""
    @ViewState private var savingPaymentMethod = false

    private var linkedFee: TransactionItem? {
        guard let id = transaction.linkedTransactionID else { return nil }
        return state.transactions.first { $0.id == id }
    }

    private var receiptImage: NSImage? {
        guard let path = transaction.receiptPath, let url = state.receipts?.url(for: path) else { return nil }
        return NSImage(contentsOf: url)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(LocalizedStringKey(title))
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
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        KindBadge(kind: transaction.kind)
                        if transaction.status == .pending {
                            Text("待确认")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Palette.orange)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(Palette.orange.opacity(0.14)))
                        } else {
                            Text("已入账")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Palette.secondaryText)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(Color.white.opacity(0.06)))
                        }
                        Spacer()
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text(amountString)
                            .font(.system(size: 32, weight: .black))
                            .monospacedDigit()
                            .foregroundStyle(transaction.kind == .income ? Palette.mint : Color.white)
                        if transaction.kind == .transfer {
                            Text("到账 \(Format.money(transaction.destinationAmount, currency: transaction.destinationCurrency))")
                                .font(.system(size: 12))
                                .foregroundStyle(Palette.secondaryText)
                            if transaction.exchangeRate != 0 {
                                Text("汇率 \(Format.plain(transaction.exchangeRate))")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Palette.secondaryText)
                            }
                            if let linkedFee {
                                Text("另含手续费/损耗 \(Format.money(linkedFee.amount, currency: linkedFee.currency))（已计入支出）")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Palette.orange.opacity(0.85))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(18)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color.white.opacity(0.04))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
                    )

                    VStack(spacing: 0) {
                        if transaction.kind == .transfer {
                            infoRow("转出账户", transaction.accountName)
                            infoRow("转入账户", transaction.destinationAccountName)
                        } else {
                            infoRow("账户", transaction.accountName)
                            infoRow("分类", AppLocalization.string(transaction.categoryName))
                        }
                        infoRow("时间", Format.dateTime(transaction.occurredAt))
                        VStack(alignment: .leading, spacing: 8) {
                            FieldLabel("支付方式")
                            HStack(spacing: 8) {
                                TextField("如：微信、支付宝、银行卡（可留空）", text: $paymentMethod)
                                    .textFieldStyle(.plain)
                                    .fieldBackground()
                                if paymentMethod.trimmingCharacters(in: .whitespacesAndNewlines) != savedPaymentMethod {
                                    Button {
                                        Task { await savePaymentMethod() }
                                    } label: {
                                        if savingPaymentMethod {
                                            ProgressView().controlSize(.small)
                                        } else {
                                            Text("保存")
                                        }
                                    }
                                    .buttonStyle(PrimaryButtonStyle())
                                    .disabled(savingPaymentMethod)
                                }
                            }
                        }
                        .padding(.vertical, 9)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(Color.white.opacity(0.05)).frame(height: 1)
                        }
                        infoRow("备注", transaction.note.isEmpty ? "—" : transaction.note)
                    }
                    .padding(.horizontal, 4)

                    if let receiptImage {
                        VStack(alignment: .leading, spacing: 8) {
                            FieldLabel("图片凭证")
                            Image(nsImage: receiptImage)
                                .resizable()
                                .scaledToFit()
                                .frame(maxHeight: 260)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
                                )
                            if let path = transaction.receiptPath, let url = state.receipts?.url(for: path) {
                                Button("在 Finder 中显示") {
                                    NSWorkspace.shared.activateFileViewerSelecting([url])
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Palette.mint)
                            }
                        }
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 12))
                            .foregroundStyle(Palette.danger)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 18)
            }
            .frame(maxHeight: 560)

            HStack(spacing: 10) {
                if transaction.status == .pending {
                    Button {
                        Task { await confirm() }
                    } label: {
                        if busy {
                            ProgressView().controlSize(.small)
                        } else {
                            Text("确认入账")
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(busy)
                }
                Spacer()
                Button {
                    confirmDelete = true
                } label: {
                    Label("删除", systemImage: "trash")
                }
                .buttonStyle(DestructiveButtonStyle())
                .disabled(busy)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .background(Color.white.opacity(0.025))
        }
        .frame(width: 560)
        .background(Palette.inkElevated)
        .alert("确定删除这笔流水吗？", isPresented: $confirmDelete) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                Task { await delete() }
            }
        } message: {
            Text(LocalizedStringKey(transaction.kind == .transfer ? "关联的手续费记录也会一并删除。" : "删除后无法恢复。"))
        }
        .onAppear {
            paymentMethod = transaction.paymentMethod
            savedPaymentMethod = transaction.paymentMethod
        }
    }

    private var title: String {
        switch transaction.kind {
        case .income: return "收入详情"
        case .expense: return "支出详情"
        case .transfer: return "转账详情"
        }
    }

    private var amountString: String {
        let sign = transaction.kind == .income ? "+" : transaction.kind == .expense ? "-" : ""
        return sign + Format.money(transaction.amount, currency: transaction.currency)
    }

    private func infoRow(_ key: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(LocalizedStringKey(key))
                .font(.system(size: 12))
                .foregroundStyle(Palette.secondaryText)
            Spacer()
            Text(value)
                .font(.system(size: 12, weight: .semibold))
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
        .padding(.vertical, 9)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.white.opacity(0.05)).frame(height: 1)
        }
    }

    private func confirm() async {
        busy = true
        defer { busy = false }
        do {
            try await state.confirmTransaction(transaction)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func delete() async {
        busy = true
        defer { busy = false }
        do {
            try await state.deleteTransaction(transaction)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func savePaymentMethod() async {
        savingPaymentMethod = true
        defer { savingPaymentMethod = false }
        do {
            let trimmed = paymentMethod.trimmingCharacters(in: .whitespacesAndNewlines)
            try await state.updatePaymentMethod(transaction, paymentMethod: trimmed)
            paymentMethod = trimmed
            savedPaymentMethod = trimmed
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
