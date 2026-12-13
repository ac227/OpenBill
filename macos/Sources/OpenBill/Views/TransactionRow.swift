import SwiftUI
import OpenBillCore

struct TransactionRow: View {
    let transaction: TransactionItem
    var onTap: (() -> Void)?

    @ViewState private var hovering = false

    var body: some View {
        Button {
            onTap?()
        } label: {
            HStack(spacing: 12) {
                icon
                VStack(alignment: .leading, spacing: 2) {
                    Text(primaryText)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Text(secondaryText)
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.secondaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 12)
                if transaction.status == .pending {
                    Text("待确认")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Palette.orange)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Palette.orange.opacity(0.15)))
                }
                VStack(alignment: .trailing, spacing: 2) {
                    Text(amountText)
                        .font(.system(size: 13, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(transaction.kind == .income ? Palette.mint : Color.white.opacity(0.9))
                    if transaction.kind == .transfer {
                        Text("→ \(Format.money(transaction.destinationAmount, currency: transaction.destinationCurrency))")
                            .font(.system(size: 10))
                            .foregroundStyle(Palette.secondaryText)
                            .monospacedDigit()
                    } else {
                        Text(Format.shortDate(transaction.occurredAt))
                            .font(.system(size: 10))
                            .foregroundStyle(Palette.tertiaryText)
                    }
                }
                .frame(minWidth: 110, alignment: .trailing)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(hovering ? Color.white.opacity(0.035) : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }

    private var icon: some View {
        let (symbol, color): (String, Color) = switch transaction.kind {
        case .income: ("arrow.down.left", Palette.mint)
        case .expense: ("arrow.up.right", Palette.orange)
        case .transfer: ("arrow.left.arrow.right", Palette.cyan)
        }
        return ZStack {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(color.opacity(0.14))
                .frame(width: 34, height: 34)
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(color)
        }
    }

    private var primaryText: String {
        if !transaction.note.isEmpty { return transaction.note }
        if !transaction.categoryName.isEmpty { return AppLocalization.string(transaction.categoryName) }
        return AppLocalization.string(transaction.kind == .income ? "收入" : transaction.kind == .transfer ? "转账" : "支出")
    }

    private var secondaryText: String {
        var parts = [transaction.accountName]
        if !transaction.destinationAccountName.isEmpty {
            parts.append("→ \(transaction.destinationAccountName)")
        } else if !transaction.categoryName.isEmpty {
            parts.append(AppLocalization.string(transaction.categoryName))
        }
        parts.append(Format.dateTime(transaction.occurredAt))
        return parts.joined(separator: " · ")
    }

    private var amountText: String {
        let sign = transaction.kind == .income ? "+" : transaction.kind == .expense ? "-" : ""
        return sign + Format.money(transaction.amount, currency: transaction.currency)
    }
}
