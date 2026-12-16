import Foundation

public enum AccountType: String, CaseIterable, Codable, Sendable {
    case cash
    case bank
    case ewallet
    case uCard = "u_card"
    case virtualCard = "virtual_card"
    case other
}

public enum CategoryKind: String, CaseIterable, Codable, Sendable {
    case income
    case expense
}

public enum TransactionKind: String, CaseIterable, Codable, Sendable {
    case income
    case expense
    case transfer
}

public enum TransactionStatus: String, CaseIterable, Codable, Sendable {
    case pending
    case confirmed
}

public enum DebtKind: String, CaseIterable, Codable, Sendable {
    case borrowed
    case lent
}

public enum RecurringFrequency: String, CaseIterable, Codable, Sendable {
    case daily
    case weekly
    case monthly
    case quarterly
    case yearly
}

public struct Account: Identifiable, Sendable, Hashable {
    public var id: String
    public var name: String
    public var type: AccountType
    public var currency: String
    public var initialBalance: Decimal
    public var color: String
    public var archived: Bool
    public var createdAt: Date
    public var balance: Decimal

    public init(
        id: String,
        name: String,
        type: AccountType,
        currency: String,
        initialBalance: Decimal,
        color: String,
        archived: Bool,
        createdAt: Date,
        balance: Decimal
    ) {
        self.id = id
        self.name = name
        self.type = type
        self.currency = currency
        self.initialBalance = initialBalance
        self.color = color
        self.archived = archived
        self.createdAt = createdAt
        self.balance = balance
    }
}

public struct AccountDraft: Sendable, Equatable {
    public var name: String
    public var type: AccountType
    public var currency: String
    public var initialBalance: Decimal
    public var color: String
    public var archived: Bool

    public init(
        name: String,
        type: AccountType = .bank,
        currency: String = "CNY",
        initialBalance: Decimal = 0,
        color: String = "#38bdf8",
        archived: Bool = false
    ) {
        self.name = name
        self.type = type
        self.currency = currency
        self.initialBalance = initialBalance
        self.color = color
        self.archived = archived
    }
}

public struct LedgerCategory: Identifiable, Sendable, Hashable {
    public var id: String
    public var name: String
    public var kind: CategoryKind
    public var icon: String
    public var builtIn: Bool

    public init(id: String, name: String, kind: CategoryKind, icon: String, builtIn: Bool) {
        self.id = id
        self.name = name
        self.kind = kind
        self.icon = icon
        self.builtIn = builtIn
    }
}

public struct CategorySpend: Identifiable, Sendable, Hashable {
    public var name: String
    public var amount: Decimal
    public var id: String { name }

    public init(name: String, amount: Decimal) {
        self.name = name
        self.amount = amount
    }
}

public struct Dashboard: Sendable, Equatable {
    public var month: String
    public var income: Decimal
    public var expense: Decimal
    public var net: Decimal
    public var currency: String
    public var categories: [CategorySpend]
    public var missingRates: [String]

    public init(
        month: String,
        income: Decimal,
        expense: Decimal,
        net: Decimal,
        currency: String,
        categories: [CategorySpend] = [],
        missingRates: [String] = []
    ) {
        self.month = month
        self.income = income
        self.expense = expense
        self.net = net
        self.currency = currency
        self.categories = categories
        self.missingRates = missingRates
    }
}

public struct TransactionItem: Identifiable, Sendable, Hashable {
    public var id: String
    public var kind: TransactionKind
    public var status: TransactionStatus
    public var accountID: String
    public var accountName: String
    public var destinationAccountID: String?
    public var destinationAccountName: String
    public var categoryID: String?
    public var categoryName: String
    public var amount: Decimal
    public var destinationAmount: Decimal
    public var currency: String
    public var destinationCurrency: String
    public var exchangeRate: Decimal
    public var occurredAt: Date
    public var note: String
    public var receiptPath: String?
    public var linkedTransactionID: String?
    public var paymentMethod: String

    public init(
        id: String,
        kind: TransactionKind,
        status: TransactionStatus,
        accountID: String,
        accountName: String,
        destinationAccountID: String?,
        destinationAccountName: String,
        categoryID: String?,
        categoryName: String,
        amount: Decimal,
        destinationAmount: Decimal,
        currency: String,
        destinationCurrency: String,
        exchangeRate: Decimal,
        occurredAt: Date,
        note: String,
        receiptPath: String?,
        linkedTransactionID: String?,
        paymentMethod: String = ""
    ) {
        self.id = id
        self.kind = kind
        self.status = status
        self.accountID = accountID
        self.accountName = accountName
        self.destinationAccountID = destinationAccountID
        self.destinationAccountName = destinationAccountName
        self.categoryID = categoryID
        self.categoryName = categoryName
        self.amount = amount
        self.destinationAmount = destinationAmount
        self.currency = currency
        self.destinationCurrency = destinationCurrency
        self.exchangeRate = exchangeRate
        self.occurredAt = occurredAt
        self.note = note
        self.receiptPath = receiptPath
        self.linkedTransactionID = linkedTransactionID
        self.paymentMethod = paymentMethod
    }
}

public struct TransactionFilter: Sendable, Equatable {
    public var status: TransactionStatus?
    public var kind: TransactionKind?
    public var accountID: String?
    public var search: String?
    public var limit: Int

    public init(
        status: TransactionStatus? = nil,
        kind: TransactionKind? = nil,
        accountID: String? = nil,
        search: String? = nil,
        limit: Int = 100
    ) {
        self.status = status
        self.kind = kind
        self.accountID = accountID
        self.search = search
        self.limit = limit
    }
}

public struct NewTransaction: Sendable {
    public var kind: TransactionKind
    public var status: TransactionStatus
    public var accountID: String
    public var destinationAccountID: String?
    public var categoryID: String?
    public var amount: Decimal
    public var destinationAmount: Decimal
    public var currency: String
    public var destinationCurrency: String
    public var exchangeRate: Decimal
    public var occurredAt: Date
    public var note: String
    public var receiptPath: String?
    public var feeAmount: Decimal
    public var feeCategoryID: String?
    public var paymentMethod: String

    public init(
        kind: TransactionKind,
        status: TransactionStatus = .confirmed,
        accountID: String,
        destinationAccountID: String? = nil,
        categoryID: String? = nil,
        amount: Decimal,
        destinationAmount: Decimal = 0,
        currency: String,
        destinationCurrency: String = "",
        exchangeRate: Decimal = 0,
        occurredAt: Date = Date(),
        note: String = "",
        receiptPath: String? = nil,
        feeAmount: Decimal = 0,
        feeCategoryID: String? = nil,
        paymentMethod: String = ""
    ) {
        self.kind = kind
        self.status = status
        self.accountID = accountID
        self.destinationAccountID = destinationAccountID
        self.categoryID = categoryID
        self.amount = amount
        self.destinationAmount = destinationAmount
        self.currency = currency
        self.destinationCurrency = destinationCurrency
        self.exchangeRate = exchangeRate
        self.occurredAt = occurredAt
        self.note = note
        self.receiptPath = receiptPath
        self.feeAmount = feeAmount
        self.feeCategoryID = feeCategoryID
        self.paymentMethod = paymentMethod
    }
}

public struct ExchangeRate: Identifiable, Sendable, Hashable {
    public var id: String
    public var fromCurrency: String
    public var toCurrency: String
    public var rate: Decimal
    public var effectiveAt: Date

    public init(id: String, fromCurrency: String, toCurrency: String, rate: Decimal, effectiveAt: Date) {
        self.id = id
        self.fromCurrency = fromCurrency
        self.toCurrency = toCurrency
        self.rate = rate
        self.effectiveAt = effectiveAt
    }
}

public struct Budget: Identifiable, Sendable, Hashable {
    public var id: String
    public var categoryID: String?
    public var categoryName: String
    public var month: Date
    public var amount: Decimal
    public var currency: String
    public var spent: Decimal

    public init(
        id: String,
        categoryID: String?,
        categoryName: String,
        month: Date,
        amount: Decimal,
        currency: String,
        spent: Decimal
    ) {
        self.id = id
        self.categoryID = categoryID
        self.categoryName = categoryName
        self.month = month
        self.amount = amount
        self.currency = currency
        self.spent = spent
    }
}

public struct BudgetDraft: Sendable {
    public var categoryID: String?
    public var month: String
    public var amount: Decimal
    public var currency: String

    public init(categoryID: String?, month: String, amount: Decimal, currency: String) {
        self.categoryID = categoryID
        self.month = month
        self.amount = amount
        self.currency = currency
    }
}

public struct Debt: Identifiable, Sendable, Hashable {
    public var id: String
    public var kind: DebtKind
    public var counterparty: String
    public var amount: Decimal
    public var currency: String
    public var occurredAt: Date
    public var dueAt: Date?
    public var note: String
    public var paid: Decimal
    public var remaining: Decimal

    public init(
        id: String,
        kind: DebtKind,
        counterparty: String,
        amount: Decimal,
        currency: String,
        occurredAt: Date,
        dueAt: Date?,
        note: String,
        paid: Decimal,
        remaining: Decimal
    ) {
        self.id = id
        self.kind = kind
        self.counterparty = counterparty
        self.amount = amount
        self.currency = currency
        self.occurredAt = occurredAt
        self.dueAt = dueAt
        self.note = note
        self.paid = paid
        self.remaining = remaining
    }
}

public struct DebtDraft: Sendable {
    public var kind: DebtKind
    public var counterparty: String
    public var amount: Decimal
    public var currency: String
    public var occurredAt: Date
    public var dueAt: Date?
    public var note: String

    public init(
        kind: DebtKind,
        counterparty: String,
        amount: Decimal,
        currency: String,
        occurredAt: Date = Date(),
        dueAt: Date? = nil,
        note: String = ""
    ) {
        self.kind = kind
        self.counterparty = counterparty
        self.amount = amount
        self.currency = currency
        self.occurredAt = occurredAt
        self.dueAt = dueAt
        self.note = note
    }
}

public struct DebtPaymentDraft: Sendable {
    public var amount: Decimal
    public var paidAt: Date
    public var note: String

    public init(amount: Decimal, paidAt: Date = Date(), note: String = "") {
        self.amount = amount
        self.paidAt = paidAt
        self.note = note
    }
}

public struct RecurringRule: Identifiable, Sendable, Hashable {
    public var id: String
    public var name: String
    public var kind: TransactionKind
    public var accountID: String
    public var accountName: String
    public var categoryID: String?
    public var categoryName: String
    public var amount: Decimal
    public var currency: String
    public var frequency: RecurringFrequency
    public var nextDue: Date
    public var note: String
    public var enabled: Bool

    public init(
        id: String,
        name: String,
        kind: TransactionKind,
        accountID: String,
        accountName: String,
        categoryID: String?,
        categoryName: String,
        amount: Decimal,
        currency: String,
        frequency: RecurringFrequency,
        nextDue: Date,
        note: String,
        enabled: Bool
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.accountID = accountID
        self.accountName = accountName
        self.categoryID = categoryID
        self.categoryName = categoryName
        self.amount = amount
        self.currency = currency
        self.frequency = frequency
        self.nextDue = nextDue
        self.note = note
        self.enabled = enabled
    }
}

public struct RecurringDraft: Sendable {
    public var name: String
    public var kind: TransactionKind
    public var accountID: String
    public var categoryID: String?
    public var amount: Decimal
    public var currency: String
    public var frequency: RecurringFrequency
    public var nextDue: Date
    public var note: String

    public init(
        name: String,
        kind: TransactionKind,
        accountID: String,
        categoryID: String?,
        amount: Decimal,
        currency: String,
        frequency: RecurringFrequency,
        nextDue: Date,
        note: String = ""
    ) {
        self.name = name
        self.kind = kind
        self.accountID = accountID
        self.categoryID = categoryID
        self.amount = amount
        self.currency = currency
        self.frequency = frequency
        self.nextDue = nextDue
        self.note = note
    }
}

public struct AppSettings: Sendable, Equatable {
    public var baseCurrency: String
    public var locale: String

    public init(baseCurrency: String = "CNY", locale: String = "zh-CN") {
        self.baseCurrency = baseCurrency
        self.locale = locale
    }
}
