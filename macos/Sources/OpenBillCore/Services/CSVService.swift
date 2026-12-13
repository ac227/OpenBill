import Foundation

/// Export/import uses a stable column format, so files exported by earlier
/// versions can be re-imported without changes.
public enum CSVService {
    public static let header = [
        "kind", "status", "account", "destination_account", "category",
        "amount", "destination_amount", "currency", "destination_currency",
        "occurred_at", "note"
    ]

    public struct SkippedRow: Sendable, Equatable {
        public var line: Int
        public var reason: String
    }

    public struct ImportResult: Sendable {
        public var transactions: [NewTransaction]
        public var skipped: [SkippedRow]
    }

    // MARK: - Export

    public static func export(_ rows: [LedgerStore.TransactionExportRow]) -> Data {
        var lines = [header.map(escape).joined(separator: ",")]
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        for row in rows {
            let fields = [
                row.kind.rawValue,
                row.status.rawValue,
                row.accountName,
                row.destinationAccountName,
                row.categoryName,
                decimalString(row.amount),
                decimalString(row.destinationAmount),
                row.currency,
                row.destinationCurrency,
                formatter.string(from: row.occurredAt),
                row.note
            ]
            lines.append(fields.map(escape).joined(separator: ","))
        }
        let text = "\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n"
        return Data(text.utf8)
    }

    // MARK: - Import

    public static func parseImport(
        data: Data,
        accounts: [Account],
        categories: [LedgerCategory]
    ) throws -> ImportResult {
        guard let text = String(data: data, encoding: .utf8) else {
            throw CSVError.invalidEncoding
        }
        let records = try parse(text)
        guard !records.isEmpty else { throw CSVError.empty }

        var start = 0
        if let first = records.first,
           first.first?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "kind" {
            start = 1
        }

        let accountByName = Dictionary(accounts.map { ($0.name, $0.id) }, uniquingKeysWith: { first, _ in first })
        let categoryByName = Dictionary(categories.map { ($0.name, $0.id) }, uniquingKeysWith: { first, _ in first })
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        let isoFractional = ISO8601DateFormatter()
        isoFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let dayFormatter = DateFormatter()
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")
        dayFormatter.dateFormat = "yyyy-MM-dd"

        var transactions: [NewTransaction] = []
        var skipped: [SkippedRow] = []

        for (offset, record) in records[start...].enumerated() {
            let line = start + offset + 1
            guard record.count >= 11 else {
                skipped.append(.init(line: line, reason: AppLocalization.format("列数不足（需要 %lld 列）", 11)))
                continue
            }
            let kindRaw = record[0].trimmingCharacters(in: .whitespacesAndNewlines)
            guard let kind = TransactionKind(rawValue: kindRaw) else {
                skipped.append(.init(line: line, reason: AppLocalization.format("未知流水类型 %@", kindRaw)))
                continue
            }
            let accountName = record[2]
            guard let accountID = accountByName[accountName] else {
                skipped.append(.init(line: line, reason: AppLocalization.format("找不到账户 %@", accountName)))
                continue
            }

            var destinationID: String?
            if kind == .transfer {
                guard let id = accountByName[record[3]] else {
                    skipped.append(.init(line: line, reason: AppLocalization.format("找不到转入账户 %@", record[3])))
                    continue
                }
                destinationID = id
            }

            var categoryID: String?
            if kind != .transfer, !record[4].isEmpty {
                categoryID = categoryByName[record[4]]
            }

            guard let amount = Decimal(string: record[5]) else {
                skipped.append(.init(line: line, reason: AppLocalization.format("金额无效 %@", record[5])))
                continue
            }
            let destinationAmount = Decimal(string: record[6]) ?? 0

            let statusRaw = record[1].trimmingCharacters(in: .whitespacesAndNewlines)
            let status = TransactionStatus(rawValue: statusRaw) ?? .confirmed

            let dateText = record[9]
            let date = iso.date(from: dateText)
                ?? isoFractional.date(from: dateText)
                ?? dayFormatter.date(from: String(dateText.prefix(10)))
                ?? Date()

            transactions.append(NewTransaction(
                kind: kind,
                status: status,
                accountID: accountID,
                destinationAccountID: destinationID,
                categoryID: categoryID,
                amount: amount,
                destinationAmount: destinationAmount,
                currency: record[7],
                destinationCurrency: record[8],
                occurredAt: date,
                note: record[10]
            ))
        }

        return ImportResult(transactions: transactions, skipped: skipped)
    }

    // MARK: - CSV parsing

    private static func parse(_ text: String) throws -> [[String]] {
        var records: [[String]] = []
        var fields: [String] = []
        var field = ""
        var inQuotes = false
        var index = text.startIndex

        while index < text.endIndex {
            let character = text[index]
            if inQuotes {
                if character == "\"" {
                    let next = text.index(after: index)
                    if next < text.endIndex, text[next] == "\"" {
                        field.append("\"")
                        index = next
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(character)
                }
            } else {
                switch character {
                case "\"":
                    inQuotes = true
                case ",":
                    fields.append(field)
                    field = ""
                // Swift treats CRLF as a single grapheme cluster, so the pair
                // must be matched explicitly as well as the individual ending.
                case "\r\n", "\n", "\r":
                    fields.append(field)
                    records.append(fields)
                    fields = []
                    field = ""
                default:
                    field.append(character)
                }
            }
            index = text.index(after: index)
        }

        if inQuotes { throw CSVError.unbalancedQuotes }
        if !field.isEmpty || !fields.isEmpty {
            fields.append(field)
            records.append(fields)
        }
        return records.filter { !($0.count == 1 && $0[0].isEmpty) }
    }

    private static func escape(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    private static func decimalString(_ value: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.usesGroupingSeparator = false
        formatter.maximumFractionDigits = 6
        formatter.minimumFractionDigits = 0
        return formatter.string(from: NSDecimalNumber(decimal: value)) ?? "\(value)"
    }
}

public enum CSVError: LocalizedError {
    case empty
    case invalidEncoding
    case unbalancedQuotes

    public var errorDescription: String? {
        switch self {
        case .empty: return AppLocalization.string("CSV 没有数据")
        case .invalidEncoding: return AppLocalization.string("CSV 不是有效的 UTF-8 文件")
        case .unbalancedQuotes: return AppLocalization.string("CSV 引号不匹配")
        }
    }
}
