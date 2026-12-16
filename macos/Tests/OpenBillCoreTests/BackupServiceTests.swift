import Foundation
import Testing
@testable import OpenBillCore

@Suite("SQL script and backups")
struct BackupServiceTests {
    @Test func splitsStatementsWithoutBreakingQuotes() {
        let script = """
            -- leading comment
            SELECT ';' AS a;
            SELECT "b;c" FROM t;
            SELECT $$;$$ AS dollar;
            /* block ; comment */
            SELECT 3
            """
        let statements = SQLScript.split(script)
        #expect(statements.count == 4)
        #expect(statements[0].contains("SELECT ';'"))
        #expect(statements[1].contains("\"b;c\""))
        #expect(statements[2].contains("$$;$$"))
        #expect(statements[3].hasSuffix("SELECT 3"))
    }

    @Test func backupAndRestoreRoundTrip() async throws {
        try await withFixture { fixture in
            let wallet = try await fixture.makeAccount("钱包", currency: "CNY", initial: 10)
            let card = try await fixture.makeAccount("U 卡", currency: "USD", initial: 5)
            let food = try await fixture.categoryID(named: "餐饮", kind: .expense)

            _ = try await fixture.store.createTransaction(NewTransaction(
                kind: .expense, accountID: wallet.id, categoryID: food,
                amount: 30, currency: "CNY", note: "带分号;的备注", paymentMethod: "微信"
            ))
            _ = try await fixture.store.createTransaction(NewTransaction(
                kind: .transfer, accountID: wallet.id, destinationAccountID: card.id,
                amount: 50, destinationAmount: 7, currency: "CNY",
                destinationCurrency: "USD", exchangeRate: 0.14, note: "换汇", feeAmount: 1
            ))
            _ = try await fixture.store.upsertBudget(BudgetDraft(
                categoryID: food, month: "2026-12", amount: 500, currency: "CNY"
            ))
            let debtID = try await fixture.store.createDebt(DebtDraft(
                kind: .borrowed, counterparty: "朋友", amount: 100, currency: "CNY"
            ))
            _ = try await fixture.store.createDebtPayment(
                debtID: debtID, draft: DebtPaymentDraft(amount: 20)
            )

            let beforeAccounts = try await fixture.store.accounts()
            let beforeTransactions = try await fixture.store.transactions(.init(limit: 100))

            let service = try BackupService(
                database: fixture.database,
                directory: fixture.root.appendingPathComponent("backups", isDirectory: true)
            )
            let backup = try await service.createBackup()
            #expect(FileManager.default.fileExists(atPath: backup.path))

            // Diverge from the backup, then restore.
            _ = try await fixture.store.createAccount(AccountDraft(name: "临时账户"))
            _ = try await fixture.store.createTransaction(NewTransaction(
                kind: .income, accountID: wallet.id, amount: 999, currency: "CNY"
            ))
            #expect(try await fixture.store.accounts().count == 3)

            try await service.restore(from: backup)

            let afterAccounts = try await fixture.store.accounts()
            let afterTransactions = try await fixture.store.transactions(.init(limit: 100))
            #expect(afterAccounts.map(\.id).sorted() == beforeAccounts.map(\.id).sorted())
            #expect(afterTransactions.count == beforeTransactions.count)
            for account in beforeAccounts {
                let restored = afterAccounts.first { $0.id == account.id }
                #expect(restored?.balance == account.balance)
            }

            // The transfer and its fee keep the bidirectional link.
            let transfer = try #require(afterTransactions.first { $0.kind == .transfer })
            let fee = try #require(afterTransactions.first { $0.id == transfer.linkedTransactionID })
            #expect(fee.linkedTransactionID == transfer.id)
            #expect(afterTransactions.contains { $0.note.contains("带分号;") })
            #expect(afterTransactions.contains { $0.note.contains("带分号;") && $0.paymentMethod == "微信" })
        }
    }
}
