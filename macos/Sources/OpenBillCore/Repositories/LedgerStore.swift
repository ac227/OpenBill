import Foundation
import Logging
import PostgresNIO

public enum LedgerError: LocalizedError {
    case accountInUse(Int)
    case accountHasRecurring
    case categoryInUse
    case categoryBuiltIn
    case notFound
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .accountInUse(let count):
            return AppLocalization.format("该账户仍被 %lld 条流水引用，请先归档或迁移这些流水", count)
        case .accountHasRecurring:
            return AppLocalization.string("该账户仍被周期记账规则使用，请先修改或删除相关规则")
        case .categoryInUse:
            return AppLocalization.string("该分类仍被流水或预算引用，无法删除")
        case .categoryBuiltIn:
            return AppLocalization.string("系统内置分类不能删除")
        case .notFound:
            return AppLocalization.string("记录不存在")
        case .invalid(let message):
            return message
        }
    }
}

/// All ledger operations. The SQL keeps the original balance and currency
/// semantics so existing ledgers continue to behave the same way.
public final class LedgerStore: @unchecked Sendable {
    public let database: Database
    public let logger: Logger

    public init(database: Database, logger: Logger = Logger(label: "openbill.store")) {
        self.database = database
        self.logger = logger
    }

    // MARK: - Settings

    public func settings() async throws -> AppSettings {
        let rows = try await database.query("SELECT key, value FROM settings")
        var values: [String: String] = [:]
        for row in rows {
            values[try row.string("key")] = try row.string("value")
        }
        return AppSettings(
            baseCurrency: values["base_currency"] ?? "CNY",
            locale: values["locale"] ?? "zh-CN"
        )
    }

    public func updateSettings(baseCurrency: String, locale: String) async throws {
        let currency = baseCurrency.uppercased()
        try await database.transaction { connection in
            try await connection.execute("""
                INSERT INTO settings(key, value) VALUES ('base_currency', \(currency))
                ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value
                """, logger: self.logger)
            try await connection.execute("""
                INSERT INTO settings(key, value) VALUES ('locale', \(locale))
                ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value
                """, logger: self.logger)
        }
    }

    // MARK: - Accounts

    public func accounts(includeArchived: Bool = true) async throws -> [Account] {
        let rows = try await database.query("""
            SELECT a.id::text AS id,
                   a.name,
                   a.type,
                   a.currency,
                   a.initial_balance,
                   a.color,
                   a.archived,
                   a.created_at,
                   a.initial_balance + COALESCE(SUM(CASE
                       WHEN t.status = 'confirmed' AND t.kind = 'income' AND t.account_id = a.id THEN t.amount
                       WHEN t.status = 'confirmed' AND t.kind = 'expense' AND t.account_id = a.id THEN -t.amount
                       WHEN t.status = 'confirmed' AND t.kind = 'transfer' AND t.account_id = a.id THEN -t.amount
                       WHEN t.status = 'confirmed' AND t.kind = 'transfer' AND t.destination_account_id = a.id THEN t.destination_amount
                       ELSE 0
                   END), 0) AS balance
            FROM accounts a
            LEFT JOIN transactions t ON t.account_id = a.id OR t.destination_account_id = a.id
            GROUP BY a.id
            ORDER BY a.archived, a.created_at
            """)
        return try rows.compactMap { row in
            if !includeArchived, try row.bool("archived") { return nil }
            return Account(
                id: try row.string("id"),
                name: try row.string("name"),
                type: AccountType(rawValue: try row.string("type")) ?? .other,
                currency: try row.string("currency"),
                initialBalance: try row.decimal("initial_balance"),
                color: try row.string("color"),
                archived: try row.bool("archived"),
                createdAt: try row.date("created_at"),
                balance: try row.decimal("balance")
            )
        }
    }

    @discardableResult
    public func createAccount(_ draft: AccountDraft) async throws -> String {
        let rows = try await database.query("""
            INSERT INTO accounts(name, type, currency, initial_balance, color)
            VALUES (\(draft.name), \(draft.type.rawValue), \(draft.currency.uppercased()), \(draft.initialBalance), \(draft.color))
            RETURNING id::text AS id
            """)
        guard let id = rows.first else { throw LedgerError.notFound }
        return try id.string("id")
    }

    public func updateAccount(id: String, draft: AccountDraft) async throws {
        try await database.execute("""
            UPDATE accounts
            SET name = \(draft.name),
                type = \(draft.type.rawValue),
                currency = \(draft.currency.uppercased()),
                initial_balance = \(draft.initialBalance),
                color = \(draft.color),
                archived = \(draft.archived)
            WHERE id = \(id)::uuid
            """)
    }

    public func deleteAccount(id: String) async throws {
        let counts = try await database.query("""
            SELECT
                (SELECT count(*) FROM transactions WHERE account_id = \(id)::uuid OR destination_account_id = \(id)::uuid) AS used,
                (SELECT count(*) FROM recurring_rules WHERE account_id = \(id)::uuid) AS recurring
            """)
        if let row = counts.first {
            let used = try row.int64("used")
            if used > 0 { throw LedgerError.accountInUse(Int(used)) }
            if try row.int64("recurring") > 0 { throw LedgerError.accountHasRecurring }
        }
        try await database.execute("DELETE FROM accounts WHERE id = \(id)::uuid")
    }

    // MARK: - Categories

    public func categories() async throws -> [LedgerCategory] {
        let rows = try await database.query("""
            SELECT id::text AS id, name, kind, icon, built_in
            FROM categories
            ORDER BY kind, built_in DESC, name
            """)
        return try rows.map { row in
            LedgerCategory(
                id: try row.string("id"),
                name: try row.string("name"),
                kind: CategoryKind(rawValue: try row.string("kind")) ?? .expense,
                icon: try row.string("icon"),
                builtIn: try row.bool("built_in")
            )
        }
    }

    @discardableResult
    public func createCategory(name: String, kind: CategoryKind, icon: String = "circle") async throws -> String {
        let rows = try await database.query("""
            INSERT INTO categories(name, kind, icon)
            VALUES (\(name), \(kind.rawValue), \(icon))
            RETURNING id::text AS id
            """)
        guard let id = rows.first else { throw LedgerError.notFound }
        return try id.string("id")
    }

    public func deleteCategory(id: String) async throws {
        let rows = try await database.query("""
            SELECT built_in,
                   (SELECT count(*) FROM transactions WHERE category_id = \(id)::uuid) AS used,
                   (SELECT count(*) FROM budgets WHERE category_id = \(id)::uuid) AS budgets,
                   (SELECT count(*) FROM recurring_rules WHERE category_id = \(id)::uuid) AS recurring
            FROM categories WHERE id = \(id)::uuid
            """)
        guard let row = rows.first else { throw LedgerError.notFound }
        if try row.bool("built_in") { throw LedgerError.categoryBuiltIn }
        if try row.int64("used") > 0 || row.int64("budgets") > 0 || row.int64("recurring") > 0 {
            throw LedgerError.categoryInUse
        }
        try await database.execute("DELETE FROM categories WHERE id = \(id)::uuid")
    }

    // MARK: - Transactions

    public func transactions(_ filter: TransactionFilter = .init()) async throws -> [TransactionItem] {
        let status: String? = filter.status?.rawValue
        let kind: String? = filter.kind?.rawValue
        let accountID: String? = filter.accountID
        let trimmed = filter.search?.trimmingCharacters(in: .whitespacesAndNewlines)
        let search: String? = (trimmed?.isEmpty ?? true) ? nil : trimmed
        let limit = max(1, min(filter.limit, 500))

        let rows = try await database.query("""
            SELECT t.id::text AS id,
                   t.kind,
                   t.status,
                   t.account_id::text AS account_id,
                   a.name AS account_name,
                   COALESCE(t.destination_account_id::text, '') AS destination_account_id,
                   COALESCE(da.name, '') AS destination_account_name,
                   COALESCE(t.category_id::text, '') AS category_id,
                   COALESCE(c.name, '') AS category_name,
                   t.amount,
                   COALESCE(t.destination_amount, 0) AS destination_amount,
                   t.currency,
                   COALESCE(t.destination_currency, '') AS destination_currency,
                   COALESCE(t.exchange_rate, 0) AS exchange_rate,
                   t.occurred_at,
                   t.note,
                   COALESCE(t.receipt_path, '') AS receipt_path,
                   COALESCE(t.linked_transaction_id::text, '') AS linked_transaction_id,
                   COALESCE(t.payment_method, '') AS payment_method
            FROM transactions t
            JOIN accounts a ON a.id = t.account_id
            LEFT JOIN accounts da ON da.id = t.destination_account_id
            LEFT JOIN categories c ON c.id = t.category_id
            WHERE (\(status)::text IS NULL OR t.status = \(status))
              AND (\(kind)::text IS NULL OR t.kind = \(kind))
              AND (\(accountID)::text IS NULL OR t.account_id = \(accountID)::uuid OR t.destination_account_id = \(accountID)::uuid)
              AND (\(search)::text IS NULL
                   OR t.note ILIKE '%' || \(search) || '%'
                   OR a.name ILIKE '%' || \(search) || '%'
                   OR COALESCE(c.name, '') ILIKE '%' || \(search) || '%')
            ORDER BY t.occurred_at DESC, t.created_at DESC
            LIMIT \(limit)
            """)
        return try rows.map { row in
            TransactionItem(
                id: try row.string("id"),
                kind: TransactionKind(rawValue: try row.string("kind")) ?? .expense,
                status: TransactionStatus(rawValue: try row.string("status")) ?? .confirmed,
                accountID: try row.string("account_id"),
                accountName: try row.string("account_name"),
                destinationAccountID: Self.nilIfEmpty(try row.string("destination_account_id")),
                destinationAccountName: try row.string("destination_account_name"),
                categoryID: Self.nilIfEmpty(try row.string("category_id")),
                categoryName: try row.string("category_name"),
                amount: try row.decimal("amount"),
                destinationAmount: try row.decimal("destination_amount"),
                currency: try row.string("currency"),
                destinationCurrency: try row.string("destination_currency"),
                exchangeRate: try row.decimal("exchange_rate"),
                occurredAt: try row.date("occurred_at"),
                note: try row.string("note"),
                receiptPath: Self.nilIfEmpty(try row.string("receipt_path")),
                linkedTransactionID: Self.nilIfEmpty(try row.string("linked_transaction_id")),
                paymentMethod: try row.string("payment_method")
            )
        }
    }

    /// Inserts the transaction and, for transfers with a fee, the linked fee
    /// expense in the same database transaction.
    @discardableResult
    public func createTransaction(_ input: NewTransaction) async throws -> String {
        try await database.transaction { connection in
            try await self.insert(input, on: connection)
        }
    }

    /// Imports a whole batch atomically. Any failure rolls the entire import back.
    @discardableResult
    public func importTransactions(_ inputs: [NewTransaction]) async throws -> Int {
        try await database.transaction { connection in
            for input in inputs {
                _ = try await self.insert(input, on: connection)
            }
            return inputs.count
        }
    }

    private func insert(_ input: NewTransaction, on connection: PostgresConnection) async throws -> String {
        let destinationAccount: String? = input.kind == .transfer ? input.destinationAccountID : nil
        let category: String? = input.kind == .transfer ? nil : input.categoryID
        let destinationAmount: Decimal? = input.kind == .transfer ? input.destinationAmount : nil
        let destinationCurrency: String? = input.kind == .transfer ? input.destinationCurrency.uppercased() : nil
        let exchangeRate: Decimal? = input.kind == .transfer && input.exchangeRate != 0 ? input.exchangeRate : nil

        let rows = try await connection.rows("""
            INSERT INTO transactions(
                kind, status, account_id, destination_account_id, category_id,
                amount, destination_amount, currency, destination_currency,
                exchange_rate, occurred_at, note, receipt_path, payment_method
            ) VALUES (
                \(input.kind.rawValue), \(input.status.rawValue), \(input.accountID)::uuid, \(destinationAccount)::uuid,
                \(category)::uuid, \(input.amount), \(destinationAmount), \(input.currency.uppercased()),
                \(destinationCurrency), \(exchangeRate), \(input.occurredAt), \(input.note), \(input.receiptPath),
                \(input.paymentMethod.trimmingCharacters(in: .whitespacesAndNewlines))
            )
            RETURNING id::text AS id
            """, logger: self.logger)
        guard let row = rows.first else { throw LedgerError.notFound }
        let id = try row.string("id")

        if input.kind == .transfer, input.feeAmount > 0 {
            var feeCategory = input.feeCategoryID
            if feeCategory == nil {
                let categoryRows = try await connection.rows("""
                    SELECT id::text AS id FROM categories
                    WHERE name = '手续费与损耗' AND kind = 'expense'
                    LIMIT 1
                    """, logger: self.logger)
                guard let first = categoryRows.first else {
                    throw LedgerError.invalid(AppLocalization.string("找不到“手续费与损耗”分类"))
                }
                feeCategory = try first.string("id")
            }
            let feeRows = try await connection.rows("""
                INSERT INTO transactions(
                    kind, status, account_id, category_id, amount, currency,
                    occurred_at, note, linked_transaction_id
                ) VALUES (
                    'expense', \(input.status.rawValue), \(input.accountID)::uuid, \(feeCategory!)::uuid,
                    \(input.feeAmount), \(input.currency.uppercased()), \(input.occurredAt),
                    \("转账手续费/损耗：" + input.note), \(id)::uuid
                )
                RETURNING id::text AS id
                """, logger: self.logger)
            guard let feeRow = feeRows.first else { throw LedgerError.notFound }
            let feeID = try feeRow.string("id")
            try await connection.execute("""
                UPDATE transactions SET linked_transaction_id = \(feeID)::uuid WHERE id = \(id)::uuid
                """, logger: self.logger)
        }
        return id
    }

    public func deleteTransaction(id: String) async throws {
        try await database.transaction { connection in
            try await connection.execute(
                "DELETE FROM transactions WHERE linked_transaction_id = \(id)::uuid",
                logger: self.logger
            )
            try await connection.execute(
                "DELETE FROM transactions WHERE id = \(id)::uuid",
                logger: self.logger
            )
        }
    }

    public func confirmTransaction(id: String) async throws {
        try await database.execute("UPDATE transactions SET status = 'confirmed' WHERE id = \(id)::uuid")
    }

    public func updateTransactionPaymentMethod(id: String, paymentMethod: String) async throws {
        let trimmed = paymentMethod.trimmingCharacters(in: .whitespacesAndNewlines)
        let rows = try await database.query(
            "UPDATE transactions SET payment_method = \(trimmed) WHERE id = \(id)::uuid RETURNING id::text AS id"
        )
        guard !rows.isEmpty else { throw LedgerError.notFound }
    }

    // MARK: - Dashboard

    public func dashboard(month: String) async throws -> Dashboard {
        let settings = try await settings()
        let base = settings.baseCurrency

        let totalsRows = try await database.query("""
            WITH converted AS (
                SELECT t.kind,
                       t.amount * CASE
                           WHEN t.currency = \(base) THEN 1
                           ELSE COALESCE(
                               (SELECT er.rate FROM exchange_rates er
                                WHERE er.from_currency = t.currency
                                  AND er.to_currency = \(base)
                                  AND er.effective_at::date <= t.occurred_at::date
                                ORDER BY er.effective_at DESC
                                LIMIT 1),
                               (SELECT 1 / er.rate FROM exchange_rates er
                                WHERE er.from_currency = \(base)
                                  AND er.to_currency = t.currency
                                  AND er.effective_at::date <= t.occurred_at::date
                                ORDER BY er.effective_at DESC
                                LIMIT 1),
                               0)
                       END AS amount
                FROM transactions t
                WHERE t.status = 'confirmed'
                  AND t.occurred_at >= \(month + "-01")::date
                  AND t.occurred_at < (\(month + "-01")::date + interval '1 month')
            )
            SELECT COALESCE(SUM(CASE WHEN kind = 'income' THEN amount ELSE 0 END), 0) AS income,
                   COALESCE(SUM(CASE WHEN kind = 'expense' THEN amount ELSE 0 END), 0) AS expense
            FROM converted
            """)
        let income = try totalsRows.first?.decimal("income") ?? 0
        let expense = try totalsRows.first?.decimal("expense") ?? 0

        let categoryRows = try await database.query("""
            SELECT COALESCE(c.name, '未分类') AS name,
                   SUM(t.amount * CASE
                       WHEN t.currency = \(base) THEN 1
                       ELSE COALESCE(
                           (SELECT er.rate FROM exchange_rates er
                            WHERE er.from_currency = t.currency
                              AND er.to_currency = \(base)
                              AND er.effective_at::date <= t.occurred_at::date
                            ORDER BY er.effective_at DESC
                            LIMIT 1),
                           (SELECT 1 / er.rate FROM exchange_rates er
                            WHERE er.from_currency = \(base)
                              AND er.to_currency = t.currency
                              AND er.effective_at::date <= t.occurred_at::date
                            ORDER BY er.effective_at DESC
                            LIMIT 1),
                           0)
                   END) AS amount
            FROM transactions t
            LEFT JOIN categories c ON c.id = t.category_id
            WHERE t.status = 'confirmed'
              AND t.kind = 'expense'
              AND t.occurred_at >= \(month + "-01")::date
              AND t.occurred_at < (\(month + "-01")::date + interval '1 month')
            GROUP BY c.name
            ORDER BY 2 DESC
            """)
        let categories = try categoryRows.map {
            CategorySpend(name: try $0.string("name"), amount: try $0.decimal("amount"))
        }

        let missingRows = try await database.query("""
            SELECT DISTINCT t.currency AS currency
            FROM transactions t
            WHERE t.status = 'confirmed'
              AND t.currency <> \(base)
              AND t.occurred_at >= \(month + "-01")::date
              AND t.occurred_at < (\(month + "-01")::date + interval '1 month')
              AND NOT EXISTS (
                  SELECT 1 FROM exchange_rates er
                  WHERE er.from_currency = t.currency
                    AND er.to_currency = \(base)
                    AND er.effective_at::date <= t.occurred_at::date
              )
              AND NOT EXISTS (
                  SELECT 1 FROM exchange_rates er
                  WHERE er.from_currency = \(base)
                    AND er.to_currency = t.currency
                    AND er.effective_at::date <= t.occurred_at::date
              )
            """)
        let missing = try missingRows.map { try $0.string("currency") }

        return Dashboard(
            month: month,
            income: income,
            expense: expense,
            net: income - expense,
            currency: base,
            categories: categories,
            missingRates: missing
        )
    }

    // MARK: - Exchange rates

    public func exchangeRates() async throws -> [ExchangeRate] {
        let rows = try await database.query("""
            SELECT id::text AS id, from_currency, to_currency, rate, effective_at
            FROM exchange_rates
            ORDER BY effective_at DESC, from_currency
            """)
        return try rows.map { row in
            ExchangeRate(
                id: try row.string("id"),
                fromCurrency: try row.string("from_currency"),
                toCurrency: try row.string("to_currency"),
                rate: try row.decimal("rate"),
                effectiveAt: try row.date("effective_at")
            )
        }
    }

    @discardableResult
    public func createExchangeRate(from: String, to: String, rate: Decimal) async throws -> String {
        guard rate > 0 else { throw LedgerError.invalid(AppLocalization.string("汇率必须大于 0")) }
        let from = from.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let to = to.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !from.isEmpty, !to.isEmpty, from != to else {
            throw LedgerError.invalid(AppLocalization.string("请选择两种不同的货币"))
        }
        let rows = try await database.query("""
            INSERT INTO exchange_rates(from_currency, to_currency, rate)
            VALUES (\(from), \(to), \(rate))
            RETURNING id::text AS id
            """)
        guard let row = rows.first else { throw LedgerError.notFound }
        return try row.string("id")
    }

    public func deleteExchangeRate(id: String) async throws {
        try await database.execute("DELETE FROM exchange_rates WHERE id = \(id)::uuid")
    }

    // MARK: - Budgets

    public func budgets(month: String) async throws -> [Budget] {
        let rows = try await database.query("""
            SELECT b.id::text AS id,
                   COALESCE(b.category_id::text, '') AS category_id,
                   COALESCE(c.name, '总预算') AS category_name,
                   b.month,
                   b.amount,
                   b.currency,
                   COALESCE(SUM(t.amount), 0) AS spent
            FROM budgets b
            LEFT JOIN categories c ON c.id = b.category_id
            LEFT JOIN transactions t
                   ON t.kind = 'expense'
                  AND t.status = 'confirmed'
                  AND t.currency = b.currency
                  AND (b.category_id IS NULL OR t.category_id = b.category_id)
                  AND date_trunc('month', t.occurred_at) = b.month
            WHERE to_char(b.month, 'YYYY-MM') = \(month)
            GROUP BY b.id, c.name
            ORDER BY c.name NULLS FIRST
            """)
        return try rows.map { row in
            Budget(
                id: try row.string("id"),
                categoryID: Self.nilIfEmpty(try row.string("category_id")),
                categoryName: try row.string("category_name"),
                month: try row.date("month"),
                amount: try row.decimal("amount"),
                currency: try row.string("currency"),
                spent: try row.decimal("spent")
            )
        }
    }

    @discardableResult
    public func upsertBudget(_ draft: BudgetDraft) async throws -> String {
        guard draft.amount > 0 else { throw LedgerError.invalid(AppLocalization.string("预算金额必须大于 0")) }
        let rows = try await database.query("""
            INSERT INTO budgets(category_id, month, amount, currency)
            VALUES (\(draft.categoryID)::uuid, \(draft.month + "-01")::date, \(draft.amount), \(draft.currency.uppercased()))
            ON CONFLICT (category_id, month) DO UPDATE
                SET amount = EXCLUDED.amount, currency = EXCLUDED.currency
            RETURNING id::text AS id
            """)
        guard let row = rows.first else { throw LedgerError.notFound }
        return try row.string("id")
    }

    public func deleteBudget(id: String) async throws {
        try await database.execute("DELETE FROM budgets WHERE id = \(id)::uuid")
    }

    // MARK: - Debts

    public func debts() async throws -> [Debt] {
        let rows = try await database.query("""
            SELECT d.id::text AS id,
                   d.kind,
                   d.counterparty,
                   d.amount,
                   d.currency,
                   d.occurred_at,
                   d.due_at,
                   d.note,
                   COALESCE(SUM(p.amount), 0) AS paid
            FROM debts d
            LEFT JOIN debt_payments p ON p.debt_id = d.id
            GROUP BY d.id
            ORDER BY d.occurred_at DESC
            """)
        return try rows.map { row in
            let amount = try row.decimal("amount")
            let paid = try row.decimal("paid")
            return Debt(
                id: try row.string("id"),
                kind: DebtKind(rawValue: try row.string("kind")) ?? .borrowed,
                counterparty: try row.string("counterparty"),
                amount: amount,
                currency: try row.string("currency"),
                occurredAt: try row.date("occurred_at"),
                dueAt: try row.optionalDate("due_at"),
                note: try row.string("note"),
                paid: paid,
                remaining: amount - paid
            )
        }
    }

    @discardableResult
    public func createDebt(_ draft: DebtDraft) async throws -> String {
        guard draft.amount > 0 else { throw LedgerError.invalid(AppLocalization.string("金额必须大于 0")) }
        let rows = try await database.query("""
            INSERT INTO debts(kind, counterparty, amount, currency, occurred_at, due_at, note)
            VALUES (\(draft.kind.rawValue), \(draft.counterparty), \(draft.amount),
                    \(draft.currency.uppercased()), \(draft.occurredAt)::date, \(draft.dueAt)::date, \(draft.note))
            RETURNING id::text AS id
            """)
        guard let row = rows.first else { throw LedgerError.notFound }
        return try row.string("id")
    }

    @discardableResult
    public func createDebtPayment(debtID: String, draft: DebtPaymentDraft) async throws -> String {
        guard draft.amount > 0 else { throw LedgerError.invalid(AppLocalization.string("还款金额必须大于 0")) }
        let rows = try await database.query("""
            INSERT INTO debt_payments(debt_id, amount, paid_at, note)
            VALUES (\(debtID)::uuid, \(draft.amount), \(draft.paidAt)::date, \(draft.note))
            RETURNING id::text AS id
            """)
        guard let row = rows.first else { throw LedgerError.notFound }
        return try row.string("id")
    }

    public func deleteDebt(id: String) async throws {
        try await database.execute("DELETE FROM debts WHERE id = \(id)::uuid")
    }

    // MARK: - Recurring

    public func recurringRules() async throws -> [RecurringRule] {
        let rows = try await database.query("""
            SELECT r.id::text AS id,
                   r.name,
                   r.kind,
                   r.account_id::text AS account_id,
                   a.name AS account_name,
                   COALESCE(r.category_id::text, '') AS category_id,
                   COALESCE(c.name, '') AS category_name,
                   r.amount,
                   r.currency,
                   r.frequency,
                   r.next_due,
                   r.note,
                   r.enabled
            FROM recurring_rules r
            JOIN accounts a ON a.id = r.account_id
            LEFT JOIN categories c ON c.id = r.category_id
            ORDER BY r.next_due
            """)
        return try rows.map { row in
            RecurringRule(
                id: try row.string("id"),
                name: try row.string("name"),
                kind: TransactionKind(rawValue: try row.string("kind")) ?? .expense,
                accountID: try row.string("account_id"),
                accountName: try row.string("account_name"),
                categoryID: Self.nilIfEmpty(try row.string("category_id")),
                categoryName: try row.string("category_name"),
                amount: try row.decimal("amount"),
                currency: try row.string("currency"),
                frequency: RecurringFrequency(rawValue: try row.string("frequency")) ?? .monthly,
                nextDue: try row.date("next_due"),
                note: try row.string("note"),
                enabled: try row.bool("enabled")
            )
        }
    }

    @discardableResult
    public func createRecurringRule(_ draft: RecurringDraft) async throws -> String {
        guard draft.amount > 0 else { throw LedgerError.invalid(AppLocalization.string("金额必须大于 0")) }
        let rows = try await database.query("""
            INSERT INTO recurring_rules(name, kind, account_id, category_id, amount, currency, frequency, next_due, note)
            VALUES (\(draft.name), \(draft.kind.rawValue), \(draft.accountID)::uuid, \(draft.categoryID)::uuid,
                    \(draft.amount), \(draft.currency.uppercased()), \(draft.frequency.rawValue), \(draft.nextDue)::date, \(draft.note))
            RETURNING id::text AS id
            """)
        guard let row = rows.first else { throw LedgerError.notFound }
        return try row.string("id")
    }

    public func setRecurringRuleEnabled(id: String, enabled: Bool) async throws {
        try await database.execute("UPDATE recurring_rules SET enabled = \(enabled) WHERE id = \(id)::uuid")
    }

    public func deleteRecurringRule(id: String) async throws {
        try await database.execute("DELETE FROM recurring_rules WHERE id = \(id)::uuid")
    }

    /// Generates pending transactions for every due rule, then advances
    /// `next_due`. Re-running for the same date is a no-op.
    @discardableResult
    public func generateRecurringTransactions() async throws -> Int {
        try await database.transaction { connection in
            let rows = try await connection.rows("""
                WITH due AS (
                    SELECT * FROM recurring_rules WHERE enabled AND next_due <= CURRENT_DATE
                ), ins AS (
                    INSERT INTO transactions(kind, status, account_id, category_id, amount, currency, occurred_at, note, recurring_rule_id)
                    SELECT kind, 'pending', account_id, category_id, amount, currency, next_due::timestamptz, note, id
                    FROM due
                    WHERE NOT EXISTS (
                        SELECT 1 FROM transactions t
                        WHERE t.recurring_rule_id = due.id AND t.occurred_at::date = due.next_due
                    )
                    RETURNING id
                )
                UPDATE recurring_rules r
                SET next_due = CASE r.frequency
                    WHEN 'daily' THEN r.next_due + 1
                    WHEN 'weekly' THEN r.next_due + 7
                    WHEN 'monthly' THEN (r.next_due + interval '1 month')::date
                    WHEN 'quarterly' THEN (r.next_due + interval '3 months')::date
                    ELSE (r.next_due + interval '1 year')::date
                END
                FROM due
                WHERE r.id = due.id
                RETURNING r.id::text AS id
                """, logger: self.logger)
            return rows.count
        }
    }

    // MARK: - Export

    public struct TransactionExportRow: Sendable {
        public var kind: TransactionKind
        public var status: TransactionStatus
        public var accountName: String
        public var destinationAccountName: String
        public var categoryName: String
        public var amount: Decimal
        public var destinationAmount: Decimal
        public var currency: String
        public var destinationCurrency: String
        public var occurredAt: Date
        public var note: String
        public var paymentMethod: String
    }

    public func exportRows() async throws -> [TransactionExportRow] {
        let rows = try await database.query("""
            SELECT t.kind,
                   t.status,
                   a.name AS account_name,
                   COALESCE(da.name, '') AS destination_account_name,
                   COALESCE(c.name, '') AS category_name,
                   t.amount,
                   COALESCE(t.destination_amount, 0) AS destination_amount,
                   t.currency,
                   COALESCE(t.destination_currency, '') AS destination_currency,
                   t.occurred_at,
                   t.note,
                   COALESCE(t.payment_method, '') AS payment_method
            FROM transactions t
            JOIN accounts a ON a.id = t.account_id
            LEFT JOIN accounts da ON da.id = t.destination_account_id
            LEFT JOIN categories c ON c.id = t.category_id
            ORDER BY t.occurred_at
            """)
        return try rows.map { row in
            TransactionExportRow(
                kind: TransactionKind(rawValue: try row.string("kind")) ?? .expense,
                status: TransactionStatus(rawValue: try row.string("status")) ?? .confirmed,
                accountName: try row.string("account_name"),
                destinationAccountName: try row.string("destination_account_name"),
                categoryName: try row.string("category_name"),
                amount: try row.decimal("amount"),
                destinationAmount: try row.decimal("destination_amount"),
                currency: try row.string("currency"),
                destinationCurrency: try row.string("destination_currency"),
                occurredAt: try row.date("occurred_at"),
                note: try row.string("note"),
                paymentMethod: try row.string("payment_method")
            )
        }
    }

    // MARK: - Helpers

    private static func nilIfEmpty(_ value: String) -> String? {
        value.isEmpty ? nil : value
    }
}

extension PostgresConnection {
    @discardableResult
    func execute(_ query: PostgresQuery, logger: Logger) async throws -> [PostgresRow] {
        try await rows(query, logger: logger)
    }
}
