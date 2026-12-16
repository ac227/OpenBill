import Foundation
import Observation
import OpenBillCore

@MainActor
@Observable
final class AppState {
    enum Phase: Equatable {
        case starting
        case ready
        case failed(String)
    }

    enum Page: String, CaseIterable, Identifiable {
        case overview
        case ai
        case transactions
        case accounts
        case budgets
        case debts
        case recurring
        case categories
        case settings

        var id: String { rawValue }

        var title: String {
            switch self {
            case .overview: return "总览"
            case .ai: return "AI 记账"
            case .transactions: return "流水"
            case .accounts: return "账户"
            case .budgets: return "预算"
            case .debts: return "借贷"
            case .recurring: return "周期"
            case .categories: return "分类"
            case .settings: return "设置"
            }
        }

        var symbol: String {
            switch self {
            case .overview: return "square.grid.2x2"
            case .ai: return "sparkles"
            case .transactions: return "list.bullet.rectangle"
            case .accounts: return "creditcard"
            case .budgets: return "gauge.with.dots.needle.67percent"
            case .debts: return "arrow.left.arrow.right.circle"
            case .recurring: return "calendar.badge.clock"
            case .categories: return "tag"
            case .settings: return "gearshape"
            }
        }
    }

    var phase: Phase = .starting
    var page: Page? = .overview
    var month: String = AppState.currentMonth()
    var settings = AppSettings()
    var accounts: [Account] = []
    var categories: [LedgerCategory] = []
    var transactions: [TransactionItem] = []
    var dashboard = Dashboard(month: "", income: 0, expense: 0, net: 0, currency: "CNY")
    var budgets: [Budget] = []
    var debts: [Debt] = []
    var recurringRules: [RecurringRule] = []
    var exchangeRates: [ExchangeRate] = []

    var showEntry = false
    var selectedTransaction: TransactionItem?
    var bannerError: String?
    var isWorking = false

    var aiBaseURL = ""
    var aiModel = ""
    var aiAPIKey = ""
    var aiSendImages = true
    var aiSession = AIImportSession()
    var aiTestMessage: String?

    private(set) var paths: AppPaths?
    private(set) var manager: PostgresManager?
    private(set) var database: Database?
    private(set) var store: LedgerStore?
    private(set) var receipts: ReceiptStore?

    var isReady: Bool { phase == .ready }
    var baseCurrency: String { settings.baseCurrency }
    var displayLocale: Locale { Locale(identifier: settings.locale) }

    /// Localizes strings that are built in Swift rather than as `Text` keys.
    func localized(_ key: String, _ arguments: CVarArg...) -> String {
        let format = AppLocalization.string(key)
        guard !arguments.isEmpty else { return format }
        return String(format: format, locale: displayLocale, arguments: arguments)
    }

    var aiConfiguration: AIConfiguration {
        AIConfiguration(
            baseURL: aiBaseURL,
            model: aiModel,
            apiKey: aiAPIKey,
            sendImages: aiSendImages
        )
    }

    var aiConfigured: Bool { aiConfiguration.isConfigured }

    // MARK: - Lifecycle

    func start() async {
        guard phase != .ready else { return }
        phase = .starting
        do {
            let paths = try AppPaths.applicationSupport()
            self.paths = paths
            try paths.createDirectories()

            let manager = PostgresManager(configuration: .init(paths: paths))
            self.manager = manager
            try await Task.detached(priority: .userInitiated) {
                try await manager.start()
            }.value

            guard let port = manager.port, let credentials = manager.credentials else {
                throw PostgresError.notRunning
            }

            let database = Database(port: port, credentials: credentials)
            database.start()
            try await Self.waitUntilReady(database)
            try await Migrations.apply(database: database)
            self.database = database

            let store = LedgerStore(database: database)
            self.store = store
            self.receipts = try ReceiptStore(directory: paths.receipts)

            try await store.generateRecurringTransactions()
            await refreshAll()
            phase = .ready
            loadAIConfiguration()
            autoBackupIfNeeded()
            #if DEBUG
            applyDebugLaunchArguments()
            #endif
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    func stop() {
        manager?.stop()
        database = nil
        store = nil
        manager = nil
    }

    func retryStart() async {
        manager?.stop()
        manager = nil
        database = nil
        store = nil
        phase = .starting
        await start()
    }

    // MARK: - Loading

    func refreshAll() async {
        guard let store else { return }
        do {
            async let settings = store.settings()
            async let accounts = store.accounts()
            async let categories = store.categories()
            async let transactions = store.transactions(.init(limit: 300))
            async let dashboard = store.dashboard(month: month)
            async let budgets = store.budgets(month: month)
            async let debts = store.debts()
            async let rules = store.recurringRules()
            async let rates = store.exchangeRates()

            self.settings = try await settings
            AppLocalization.locale = displayLocale
            Format.locale = displayLocale
            self.accounts = try await accounts
            self.categories = try await categories
            self.transactions = try await transactions
            self.dashboard = try await dashboard
            self.budgets = try await budgets
            self.debts = try await debts
            self.recurringRules = try await rules
            self.exchangeRates = try await rates
        } catch {
            bannerError = error.localizedDescription
        }
    }

    func refreshMonth() async {
        guard let store else { return }
        do {
            dashboard = try await store.dashboard(month: month)
            budgets = try await store.budgets(month: month)
        } catch {
            bannerError = error.localizedDescription
        }
    }

    func setMonth(_ value: String) async {
        month = value
        await refreshMonth()
    }

    // MARK: - Mutations

    func createTransaction(_ input: NewTransaction) async throws {
        guard let store else { throw DatabaseError.notStarted }
        _ = try await store.createTransaction(input)
        await refreshAll()
    }

    func confirmTransaction(_ transaction: TransactionItem) async throws {
        guard let store else { throw DatabaseError.notStarted }
        try await store.confirmTransaction(id: transaction.id)
        await refreshAll()
    }

    func deleteTransaction(_ transaction: TransactionItem) async throws {
        guard let store else { throw DatabaseError.notStarted }
        try await store.deleteTransaction(id: transaction.id)
        await refreshAll()
    }

    func updatePaymentMethod(_ transaction: TransactionItem, paymentMethod: String) async throws {
        guard let store else { throw DatabaseError.notStarted }
        try await store.updateTransactionPaymentMethod(id: transaction.id, paymentMethod: paymentMethod)
        await refreshAll()
    }

    func createAccount(_ draft: AccountDraft) async throws {
        guard let store else { throw DatabaseError.notStarted }
        _ = try await store.createAccount(draft)
        await refreshAll()
    }

    func updateAccount(_ account: Account, draft: AccountDraft) async throws {
        guard let store else { throw DatabaseError.notStarted }
        try await store.updateAccount(id: account.id, draft: draft)
        await refreshAll()
    }

    func deleteAccount(_ account: Account) async throws {
        guard let store else { throw DatabaseError.notStarted }
        try await store.deleteAccount(id: account.id)
        await refreshAll()
    }

    func createCategory(name: String, kind: CategoryKind) async throws {
        guard let store else { throw DatabaseError.notStarted }
        _ = try await store.createCategory(name: name, kind: kind)
        await refreshAll()
    }

    func deleteCategory(_ category: LedgerCategory) async throws {
        guard let store else { throw DatabaseError.notStarted }
        try await store.deleteCategory(id: category.id)
        await refreshAll()
    }

    func upsertBudget(_ draft: BudgetDraft) async throws {
        guard let store else { throw DatabaseError.notStarted }
        _ = try await store.upsertBudget(draft)
        await refreshAll()
    }

    func deleteBudget(_ budget: Budget) async throws {
        guard let store else { throw DatabaseError.notStarted }
        try await store.deleteBudget(id: budget.id)
        await refreshAll()
    }

    func createDebt(_ draft: DebtDraft) async throws {
        guard let store else { throw DatabaseError.notStarted }
        _ = try await store.createDebt(draft)
        await refreshAll()
    }

    func createDebtPayment(_ debt: Debt, draft: DebtPaymentDraft) async throws {
        guard let store else { throw DatabaseError.notStarted }
        _ = try await store.createDebtPayment(debtID: debt.id, draft: draft)
        await refreshAll()
    }

    func deleteDebt(_ debt: Debt) async throws {
        guard let store else { throw DatabaseError.notStarted }
        try await store.deleteDebt(id: debt.id)
        await refreshAll()
    }

    func createRecurringRule(_ draft: RecurringDraft) async throws {
        guard let store else { throw DatabaseError.notStarted }
        _ = try await store.createRecurringRule(draft)
        _ = try await store.generateRecurringTransactions()
        await refreshAll()
    }

    func toggleRecurringRule(_ rule: RecurringRule) async throws {
        guard let store else { throw DatabaseError.notStarted }
        try await store.setRecurringRuleEnabled(id: rule.id, enabled: !rule.enabled)
        await refreshAll()
    }

    func deleteRecurringRule(_ rule: RecurringRule) async throws {
        guard let store else { throw DatabaseError.notStarted }
        try await store.deleteRecurringRule(id: rule.id)
        await refreshAll()
    }

    func saveSettings(baseCurrency: String, locale: String) async throws {
        guard let store else { throw DatabaseError.notStarted }
        try await store.updateSettings(baseCurrency: baseCurrency, locale: locale)
        await refreshAll()
    }

    func createExchangeRate(from: String, to: String, rate: Decimal) async throws {
        guard let store else { throw DatabaseError.notStarted }
        _ = try await store.createExchangeRate(from: from, to: to, rate: rate)
        await refreshAll()
    }

    func deleteExchangeRate(_ rate: ExchangeRate) async throws {
        guard let store else { throw DatabaseError.notStarted }
        try await store.deleteExchangeRate(id: rate.id)
        await refreshAll()
    }

    /// Runs a mutation and surfaces any failure in the global banner.
    func perform(_ action: @escaping () async throws -> Void) async {
        do {
            try await action()
        } catch {
            bannerError = error.localizedDescription
        }
    }

    // MARK: - Data portability

    func exportCSVData() async throws -> Data {
        guard let store else { throw DatabaseError.notStarted }
        let rows = try await store.exportRows()
        return CSVService.export(rows)
    }

    @discardableResult
    func importCSV(data: Data) async throws -> CSVService.ImportResult {
        guard let store else { throw DatabaseError.notStarted }
        let result = try CSVService.parseImport(data: data, accounts: accounts, categories: categories)
        guard !result.transactions.isEmpty else {
            throw LedgerError.invalid(AppLocalization.format("没有可导入的行（跳过 %lld 行）", result.skipped.count))
        }
        _ = try await store.importTransactions(result.transactions)
        await refreshAll()
        return result
    }

    func backupURL() async throws -> URL {
        try await makeBackupService().createBackup()
    }

    func restoreBackup(from url: URL) async throws {
        let service = try makeBackupService()
        try await service.restore(from: url)
        await refreshAll()
    }

    func availableBackups() -> [URL] {
        (try? makeBackupService().backups()) ?? []
    }

    func backupsDirectory() -> URL? {
        paths?.backups
    }

    private func makeBackupService() throws -> BackupService {
        guard let database, let paths else { throw PostgresError.notRunning }
        return try BackupService(database: database, directory: paths.backups)
    }

    private func autoBackupIfNeeded() {
        guard let service = try? makeBackupService() else { return }
        let needsBackup: Bool
        if let latest = service.latestBackupDate() {
            needsBackup = Date().timeIntervalSince(latest) > 24 * 60 * 60
        } else {
            needsBackup = true
        }
        guard needsBackup else { return }
        Task.detached(priority: .utility) {
            _ = try? await service.createBackup()
            service.prune(keeping: 7)
        }
    }

    // MARK: - AI bookkeeping

    func loadAIConfiguration() {
        let defaults = UserDefaults.standard
        aiBaseURL = defaults.string(forKey: "ai.baseURL") ?? ""
        aiModel = defaults.string(forKey: "ai.model") ?? ""
        aiSendImages = defaults.object(forKey: "ai.sendImages") as? Bool ?? true
        aiAPIKey = AICredentialStore.read(from: paths?.root) ?? ""
    }

    func saveAIConfiguration(
        baseURL: String,
        model: String,
        apiKey: String,
        sendImages: Bool
    ) throws {
        let trimmedURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)

        try AICredentialStore.save(trimmedKey, in: paths?.root)
        let defaults = UserDefaults.standard
        defaults.set(trimmedURL, forKey: "ai.baseURL")
        defaults.set(trimmedModel, forKey: "ai.model")
        defaults.set(sendImages, forKey: "ai.sendImages")

        aiBaseURL = trimmedURL
        aiModel = trimmedModel
        aiAPIKey = trimmedKey
        aiSendImages = sendImages
    }

    func testAIConnection() async throws -> String {
        let client = OpenAICompatibleClient(configuration: aiConfiguration)
        return try await client.testConnection()
    }

    func addAIFiles(_ urls: [URL]) {
        guard let paths else {
            bannerError = DatabaseError.notStarted.localizedDescription
            return
        }
        do {
            try aiSession.addFiles(urls, root: paths.root)
        } catch {
            bannerError = error.localizedDescription
        }
    }

    func analyzeAIFiles() {
        guard let store else {
            bannerError = DatabaseError.notStarted.localizedDescription
            return
        }
        let context = AILedgerContext(
            accounts: accounts.filter { !$0.archived },
            categories: categories,
            baseCurrency: baseCurrency,
            locale: settings.locale,
            recentTransactions: transactions
        )
        aiSession.analyze(
            configuration: aiConfiguration,
            context: context,
            searcher: store
        )
    }

    func submitAIAnswers() {
        aiSession.submitAnswers()
    }

    func importAIProposals() async {
        guard let store, let receipts else {
            bannerError = DatabaseError.notStarted.localizedDescription
            return
        }
        do {
            _ = try await aiSession.importProposals(
                store: store,
                receipts: receipts,
                accounts: accounts,
                categories: categories
            )
            await refreshAll()
        } catch {
            bannerError = error.localizedDescription
        }
    }

    func resetAISession() {
        aiSession.reset()
    }

    // MARK: - Helpers

    #if DEBUG
    /// Debug builds accept `--page <name>`, `--new-entry` and
    /// `--first-transaction` so each screen can be exercised without UI
    /// automation (Command Line Tools have no XCUITest).
    private func applyDebugLaunchArguments() {
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "--page"),
           index + 1 < arguments.count,
           let selected = Page(rawValue: arguments[index + 1]) {
            page = selected
        }
        if arguments.contains("--new-entry") {
            showEntry = true
        }
        if arguments.contains("--first-transaction"), let first = transactions.first {
            selectedTransaction = first
        }
    }
    #endif

    static func currentMonth() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM"
        return formatter.string(from: Date())
    }

    private static func waitUntilReady(_ database: Database) async throws {
        var lastError: Error?
        for _ in 0..<100 {
            do {
                _ = try await database.query("SELECT 1")
                return
            } catch {
                lastError = error
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }
        throw lastError ?? DatabaseError.notStarted
    }
}
