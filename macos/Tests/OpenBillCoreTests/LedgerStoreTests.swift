import Foundation
import Testing
@testable import OpenBillCore

@Suite(.serialized)
struct LedgerStoreTests {
    @Test func seedsAndSettings() async throws {
        try await withFixture { fixture in
            let settings = try await fixture.store.settings()
            #expect(settings.baseCurrency == "CNY")
            #expect(settings.locale == "zh-CN")

            let categories = try await fixture.store.categories()
            #expect(categories.filter(\.builtIn).count == 8)
        }
    }

    @Test func accountBalances() async throws {
        try await withFixture { fixture in
            let cash = try await fixture.makeAccount("现金", initial: 100)
            let bank = try await fixture.makeAccount("银行卡", initial: 1000)
            let usd = try await fixture.makeAccount("美元卡", currency: "USD")
            let dining = try await fixture.categoryID(named: "餐饮", kind: .expense)
            let salary = try await fixture.categoryID(named: "工资", kind: .income)

            try await fixture.store.createTransaction(NewTransaction(
                kind: .income,
                accountID: cash.id,
                categoryID: salary,
                amount: 500,
                currency: "CNY"
            ))
            try await fixture.store.createTransaction(NewTransaction(
                kind: .expense,
                accountID: bank.id,
                categoryID: dining,
                amount: 120,
                currency: "CNY"
            ))
            try await fixture.store.createTransaction(NewTransaction(
                kind: .transfer,
                accountID: bank.id,
                destinationAccountID: usd.id,
                amount: 300,
                destinationAmount: 40,
                currency: "CNY",
                destinationCurrency: "USD",
                exchangeRate: Decimal(string: "0.1333333333")!
            ))

            let accounts = try await fixture.store.accounts()
            #expect(accounts.first { $0.id == cash.id }?.balance == 600)
            #expect(accounts.first { $0.id == bank.id }?.balance == 580)
            #expect(accounts.first { $0.id == usd.id }?.balance == 40)
        }
    }

    @Test func transferFeeCreatesLinkedExpenseAndCascades() async throws {
        try await withFixture { fixture in
            let source = try await fixture.makeAccount("转出", initial: 1000)
            let target = try await fixture.makeAccount("转入")

            let transferID = try await fixture.store.createTransaction(NewTransaction(
                kind: .transfer,
                accountID: source.id,
                destinationAccountID: target.id,
                amount: 200,
                destinationAmount: 195,
                currency: "CNY",
                destinationCurrency: "CNY",
                note: "跨行",
                feeAmount: 5
            ))

            let transactions = try await fixture.store.transactions(.init(limit: 50))
            #expect(transactions.count == 2)
            let transfer = try #require(transactions.first { $0.id == transferID })
            let fee = try #require(transactions.first { $0.id == transfer.linkedTransactionID })
            #expect(fee.kind == .expense)
            #expect(fee.amount == 5)
            #expect(fee.categoryName == "手续费与损耗")
            #expect(fee.linkedTransactionID == transferID)

            let sourceAfter = (try await fixture.store.accounts()).first { $0.id == source.id }
            #expect(sourceAfter?.balance == 795)

            try await fixture.store.deleteTransaction(id: transferID)
            let remaining = try await fixture.store.transactions(.init(limit: 50))
            #expect(remaining.isEmpty)
            let sourceRestored = (try await fixture.store.accounts()).first { $0.id == source.id }
            #expect(sourceRestored?.balance == 1000)
        }
    }

    @Test func dashboardCurrencyConversionAndMissingRates() async throws {
        try await withFixture { fixture in
            let cny = try await fixture.makeAccount("人民币")
            let usd = try await fixture.makeAccount("美元", currency: "USD")
            let dining = try await fixture.categoryID(named: "餐饮", kind: .expense)

            try await fixture.store.createExchangeRate(from: "USD", to: "CNY", rate: 7)
            try await fixture.store.createTransaction(NewTransaction(
                kind: .expense,
                accountID: usd.id,
                categoryID: dining,
                amount: 10,
                currency: "USD"
            ))
            try await fixture.store.createTransaction(NewTransaction(
                kind: .expense,
                accountID: cny.id,
                categoryID: dining,
                amount: 30,
                currency: "CNY"
            ))

            let month = Self.monthString(Date())
            let dashboard = try await fixture.store.dashboard(month: month)
            #expect(dashboard.currency == "CNY")
            #expect(dashboard.expense == 100)
            #expect(dashboard.categories.first?.name == "餐饮")
            #expect(dashboard.categories.first?.amount == 100)
            #expect(dashboard.missingRates.isEmpty)

            // A currency without a rate must be reported, not silently added.
            let eur = try await fixture.makeAccount("欧元", currency: "EUR")
            try await fixture.store.createTransaction(NewTransaction(
                kind: .expense,
                accountID: eur.id,
                categoryID: dining,
                amount: 5,
                currency: "EUR"
            ))
            let dashboard2 = try await fixture.store.dashboard(month: month)
            #expect(dashboard2.expense == 100)
            #expect(dashboard2.missingRates == ["EUR"])
        }
    }

    @Test func dashboardUsesInverseExchangeRate() async throws {
        try await withFixture { fixture in
            let cny = try await fixture.makeAccount("人民币")
            let usd = try await fixture.makeAccount("美元", currency: "USD")
            let dining = try await fixture.categoryID(named: "餐饮", kind: .expense)

            // 反过来记录：1 CNY = 0.5 USD，仪表盘应自动用倒数折算。
            try await fixture.store.createExchangeRate(from: "CNY", to: "USD", rate: Decimal(string: "0.5")!)
            try await fixture.store.createTransaction(NewTransaction(
                kind: .expense,
                accountID: usd.id,
                categoryID: dining,
                amount: 10,
                currency: "USD"
            ))
            try await fixture.store.createTransaction(NewTransaction(
                kind: .expense,
                accountID: cny.id,
                categoryID: dining,
                amount: 5,
                currency: "CNY"
            ))

            let dashboard = try await fixture.store.dashboard(month: Self.monthString(Date()))
            #expect(dashboard.expense == 25)
            #expect(dashboard.missingRates.isEmpty)

            let jpy = try await fixture.makeAccount("日元", currency: "JPY")
            try await fixture.store.createTransaction(NewTransaction(
                kind: .expense,
                accountID: jpy.id,
                categoryID: dining,
                amount: 100,
                currency: "JPY"
            ))
            let dashboard2 = try await fixture.store.dashboard(month: Self.monthString(Date()))
            #expect(dashboard2.expense == 25)
            #expect(dashboard2.missingRates == ["JPY"])
        }
    }

    @Test func budgetsAndDebts() async throws {
        try await withFixture { fixture in
            let cny = try await fixture.makeAccount("人民币")
            let dining = try await fixture.categoryID(named: "餐饮", kind: .expense)
            let month = Self.monthString(Date())

            try await fixture.store.createTransaction(NewTransaction(
                kind: .expense,
                accountID: cny.id,
                categoryID: dining,
                amount: 80,
                currency: "CNY"
            ))
            try await fixture.store.upsertBudget(BudgetDraft(
                categoryID: dining,
                month: month,
                amount: 300,
                currency: "CNY"
            ))
            try await fixture.store.upsertBudget(BudgetDraft(
                categoryID: nil,
                month: month,
                amount: 1000,
                currency: "CNY"
            ))

            let budgets = try await fixture.store.budgets(month: month)
            #expect(budgets.count == 2)
            #expect(budgets.first { $0.categoryID == dining }?.spent == 80)
            #expect(budgets.first { $0.categoryID == nil }?.spent == 80)

            let debtID = try await fixture.store.createDebt(DebtDraft(
                kind: .lent,
                counterparty: "小明",
                amount: 500,
                currency: "CNY"
            ))
            try await fixture.store.createDebtPayment(
                debtID: debtID,
                draft: DebtPaymentDraft(amount: 200, note: "第一期")
            )
            let debt = (try await fixture.store.debts()).first { $0.id == debtID }
            #expect(debt?.paid == 200)
            #expect(debt?.remaining == 300)
        }
    }

    @Test func recurringGenerationIsIdempotent() async throws {
        try await withFixture { fixture in
            let account = try await fixture.makeAccount("工资卡")
            let salary = try await fixture.categoryID(named: "工资", kind: .income)
            let ruleID = try await fixture.store.createRecurringRule(RecurringDraft(
                name: "月薪",
                kind: .income,
                accountID: account.id,
                categoryID: salary,
                amount: 1000,
                currency: "CNY",
                frequency: .monthly,
                nextDue: Date()
            ))

            _ = try await fixture.store.generateRecurringTransactions()
            let first = try await fixture.store.transactions(.init(limit: 50))
            #expect(first.count == 1)
            #expect(first.first?.status == .pending)

            _ = try await fixture.store.generateRecurringTransactions()
            let second = try await fixture.store.transactions(.init(limit: 50))
            #expect(second.count == 1)

            let rule = (try await fixture.store.recurringRules()).first { $0.id == ruleID }
            #expect(rule?.nextDue ?? Date() > Date())

            // Pending transactions do not affect the balance until confirmed.
            let accounts = try await fixture.store.accounts()
            #expect(accounts.first { $0.id == account.id }?.balance == 0)
            try await fixture.store.confirmTransaction(id: try #require(first.first).id)
            let confirmed = try await fixture.store.accounts()
            #expect(confirmed.first { $0.id == account.id }?.balance == 1000)
        }
    }

    private static func monthString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM"
        return formatter.string(from: date)
    }
}
