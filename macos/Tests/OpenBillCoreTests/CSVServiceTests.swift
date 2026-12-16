import Foundation
import Testing
@testable import OpenBillCore

@Suite("CSV export and import")
struct CSVServiceTests {
    @Test func parsesMinimalCSV() throws {
        let csv = "kind,status,account,destination_account,category,amount,destination_amount,currency,destination_currency,occurred_at,note,payment_method\r\n"
            + "income,confirmed,Wallet,,,1,0,CNY,,2026-01-01T00:00:00Z,hi,微信\r\n"
        let account = Account(
            id: "00000000-0000-0000-0000-000000000001",
            name: "Wallet",
            type: .cash,
            currency: "CNY",
            initialBalance: 0,
            color: "#ffffff",
            archived: false,
            createdAt: Date(),
            balance: 0
        )
        let result = try CSVService.parseImport(data: Data(csv.utf8), accounts: [account], categories: [])
        #expect(result.transactions.count == 1)
    }

    @Test func parsesLegacyElevenColumnCSV() throws {
        let csv = "kind,status,account,destination_account,category,amount,destination_amount,currency,destination_currency,occurred_at,note\r\n"
            + "expense,confirmed,Wallet,,,12.5,0,CNY,,2026-01-01T00:00:00Z,午饭\r\n"
        let account = Account(
            id: "00000000-0000-0000-0000-000000000001",
            name: "Wallet",
            type: .cash,
            currency: "CNY",
            initialBalance: 0,
            color: "#ffffff",
            archived: false,
            createdAt: Date(),
            balance: 0
        )
        let result = try CSVService.parseImport(data: Data(csv.utf8), accounts: [account], categories: [])
        #expect(result.skipped.isEmpty)
        #expect(result.transactions.count == 1)
        #expect(result.transactions[0].paymentMethod == "")
    }

    @Test func exportThenImportReproducesBalances() async throws {
        try await withFixture { source in
            let wallet = try await source.makeAccount("钱包", currency: "CNY", initial: 10)
            let card = try await source.makeAccount("美元卡", currency: "USD", initial: 5)
            let food = try await source.categoryID(named: "餐饮", kind: .expense)
            let salary = try await source.categoryID(named: "工资", kind: .income)

            _ = try await source.store.createTransaction(NewTransaction(
                kind: .income, accountID: wallet.id, categoryID: salary,
                amount: 100, currency: "CNY", note: "工资 \"六月\""
            ))
            _ = try await source.store.createTransaction(NewTransaction(
                kind: .expense, accountID: wallet.id, categoryID: food,
                amount: 30, currency: "CNY", note: "午饭, 加饮料", paymentMethod: "微信"
            ))
            _ = try await source.store.createTransaction(NewTransaction(
                kind: .transfer, accountID: wallet.id, destinationAccountID: card.id,
                amount: 50, destinationAmount: 7, currency: "CNY",
                destinationCurrency: "USD", exchangeRate: 0.14, note: "换汇", feeAmount: 1
            ))

            let sourceAccounts = try await source.store.accounts()
            let rows = try await source.store.exportRows()
            let data = CSVService.export(rows)

            try await withFixture { target in
                _ = try await target.makeAccount("钱包", currency: "CNY", initial: 10)
                _ = try await target.makeAccount("美元卡", currency: "USD", initial: 5)
                let accounts = try await target.store.accounts()
                let categories = try await target.store.categories()
                let parsed = try CSVService.parseImport(
                    data: data,
                    accounts: accounts,
                    categories: categories
                )
                #expect(parsed.skipped.isEmpty)
                #expect(parsed.transactions.count == 4)
                _ = try await target.store.importTransactions(parsed.transactions)

                let targetAccounts = try await target.store.accounts()
                for account in sourceAccounts {
                    let copy = targetAccounts.first { $0.name == account.name }
                    #expect(copy?.balance == account.balance)
                }
                let targetTransactions = try await target.store.transactions(.init(limit: 100))
                #expect(targetTransactions.count == 4)
                #expect(targetTransactions.contains { $0.note == "午饭, 加饮料" && $0.paymentMethod == "微信" })
                #expect(targetTransactions.contains { $0.note.hasPrefix("工资 \"六月\"") })
            }
        }
    }
}
