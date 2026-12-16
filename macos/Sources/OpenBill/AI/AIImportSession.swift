import Foundation
import Observation
import OpenBillCore

struct AISessionFile: Identifiable, Sendable, Equatable {
    enum Kind: String, Sendable {
        case table
        case pdf
        case image
        case text

        var symbol: String {
            switch self {
            case .table: return "tablecells"
            case .pdf: return "doc.richtext"
            case .image: return "photo"
            case .text: return "doc.text"
            }
        }

        var label: String {
            switch self {
            case .table: return AppLocalization.string("表格")
            case .pdf: return "PDF"
            case .image: return AppLocalization.string("图片")
            case .text: return AppLocalization.string("文本")
            }
        }
    }

    var id = UUID()
    var displayName: String
    var url: URL
    var size: Int64
    var kind: Kind

    var sizeText: String {
        ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }
}

enum AIImportError: LocalizedError {
    case noFiles
    case tooManyFiles
    case fileTooLarge(String)
    case nothingSelected
    case invalidProposal(String)

    var errorDescription: String? {
        switch self {
        case .noFiles:
            return AppLocalization.string("请先拖入或选择账单文件。")
        case .tooManyFiles:
            return AppLocalization.string("一次最多分析 6 个文件。")
        case .fileTooLarge(let name):
            return AppLocalization.format("%@ 超过 20MB，请先拆分或压缩。", name)
        case .nothingSelected:
            return AppLocalization.string("没有可导入的流水；请勾选至少一条并补全账户和金额。")
        case .invalidProposal(let detail):
            return AppLocalization.format("流水无效：%@", detail)
        }
    }
}

@MainActor
@Observable
final class AIImportSession {
    enum Phase: Equatable {
        case idle
        case extracting
        case analyzing
        case questions
        case ready
        case importing
        case completed
        case failed
    }

    var phase: Phase = .idle
    var files: [AISessionFile] = []
    var documents: [ExtractedDocument] = []
    var questions: [AIQuestion] = []
    var answers: [String: String] = [:]
    var proposals: [AIProposedTransaction] = []
    var summary = ""
    var warnings: [String] = []
    var errorMessage: String?
    var progressText: String?
    var completionMessage: String?
    var mode: AIAnalysisMode = .tools

    private var agent: AIAgent?
    private var sessionDirectory: URL?
    private var task: Task<Void, Never>?

    var isBusy: Bool {
        phase == .extracting || phase == .analyzing || phase == .importing
    }

    var canAnalyze: Bool {
        !files.isEmpty && !isBusy
    }

    var selectedCount: Int {
        proposals.filter { $0.isIncluded && $0.canImport }.count
    }

    // MARK: - Files

    func addFiles(_ urls: [URL], root: URL) throws {
        guard files.count + urls.count <= 6 else { throw AIImportError.tooManyFiles }
        if sessionDirectory == nil {
            let directory = root
                .appendingPathComponent("ai-imports", isDirectory: true)
                .appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            sessionDirectory = directory
        }
        guard let sessionDirectory else { return }

        for url in urls {
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }

            let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
            if values?.isDirectory == true { continue }
            let size = Int64(values?.fileSize ?? 0)
            guard size <= 20 * 1024 * 1024 else {
                throw AIImportError.fileTooLarge(url.lastPathComponent)
            }

            let displayName = uniqueDisplayName(for: url.lastPathComponent)
            let ext = url.pathExtension
            let base = sessionDirectory.appendingPathComponent(UUID().uuidString)
            let destination = ext.isEmpty ? base : base.appendingPathExtension(ext)
            try FileManager.default.copyItem(at: url, to: destination)

            files.append(AISessionFile(
                displayName: displayName,
                url: destination,
                size: size,
                kind: Self.kind(for: ext)
            ))
        }
        phase = .idle
        errorMessage = nil
        completionMessage = nil
    }

    func removeFile(_ file: AISessionFile) {
        try? FileManager.default.removeItem(at: file.url)
        files.removeAll { $0.id == file.id }
        if files.isEmpty {
            cleanupDirectory()
            phase = .idle
        }
    }

    private func uniqueDisplayName(for name: String) -> String {
        guard files.contains(where: { $0.displayName == name }) else { return name }
        let url = URL(fileURLWithPath: name)
        let base = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        var index = 2
        while true {
            let candidate = ext.isEmpty ? "\(base) (\(index))" : "\(base) (\(index)).\(ext)"
            if !files.contains(where: { $0.displayName == candidate }) {
                return candidate
            }
            index += 1
        }
    }

    private static func kind(for ext: String) -> AISessionFile.Kind {
        switch ext.lowercased() {
        case "pdf": return .pdf
        case "png", "jpg", "jpeg", "heic", "heif", "gif", "webp", "tiff", "bmp": return .image
        case "csv", "tsv", "xlsx": return .table
        default: return .text
        }
    }

    // MARK: - Analysis

    func analyze(
        configuration: AIConfiguration,
        context: AILedgerContext,
        searcher: any AILedgerSearching
    ) {
        guard !files.isEmpty else {
            errorMessage = AIImportError.noFiles.localizedDescription
            return
        }
        guard configuration.isConfigured else {
            errorMessage = AIError.notConfigured.localizedDescription
            return
        }

        task?.cancel()
        errorMessage = nil
        completionMessage = nil
        questions = []
        answers = [:]
        proposals = []
        summary = ""
        warnings = []
        phase = .extracting
        progressText = AppLocalization.string("正在提取文件内容…")

        let urls = files.map(\.url)
        let displayNames = Dictionary(uniqueKeysWithValues: files.map { ($0.url, $0.displayName) })

        task = Task { [weak self] in
            do {
                var extracted = try await Task.detached(priority: .userInitiated) {
                    try DocumentExtractor().extract(urls: urls)
                }.value

                guard let self, !Task.isCancelled else { return }
                extracted = extracted.map { document in
                    var copy = document
                    copy.fileName = displayNames[document.localURL] ?? document.fileName
                    return copy
                }
                self.documents = extracted
                self.phase = .analyzing
                self.progressText = AppLocalization.string("正在请求 AI 分析…")

                let client = OpenAICompatibleClient(configuration: configuration)
                let agent = AIAgent(
                    client: client,
                    context: context,
                    searcher: searcher,
                    prefersImages: configuration.sendImages,
                    onProgress: { [weak self] text in
                        Task { @MainActor in
                            guard let self, self.phase == .analyzing else { return }
                            self.progressText = text
                        }
                    }
                )
                self.agent = agent
                let result = try await agent.start(documents: extracted)
                guard !Task.isCancelled else { return }
                self.apply(result)
            } catch {
                guard let self else { return }
                if Task.isCancelled { return }
                self.fail(error)
            }
        }
    }

    func submitAnswers() {
        guard let agent else { return }
        let payload = answers
        phase = .analyzing
        progressText = AppLocalization.string("正在根据回答继续分析…")
        errorMessage = nil

        task = Task { [weak self] in
            do {
                let result = try await agent.answer(payload)
                guard let self, !Task.isCancelled else { return }
                self.apply(result)
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.fail(error)
            }
        }
    }

    private func apply(_ result: AIAgentResult) {
        questions = result.questions
        proposals = result.proposals
        summary = result.summary
        warnings = result.warnings
        mode = result.mode
        progressText = nil
        errorMessage = nil
        answers = [:]

        if result.needsAnswers {
            phase = .questions
        } else {
            phase = .ready
            if proposals.isEmpty && summary.isEmpty {
                errorMessage = AppLocalization.string("AI 没有识别出可导入的流水。可以换一个文件或补充说明后重试。")
            }
        }
    }

    private func fail(_ error: Error) {
        phase = .failed
        progressText = nil
        errorMessage = error.localizedDescription
    }

    func cancel() {
        task?.cancel()
        task = nil
        phase = .idle
        progressText = nil
    }

    // MARK: - Import

    func importProposals(
        store: LedgerStore,
        receipts: ReceiptStore,
        accounts: [Account],
        categories: [LedgerCategory]
    ) async throws -> Int {
        let selected = proposals.filter { $0.isIncluded && $0.canImport }
        guard !selected.isEmpty else { throw AIImportError.nothingSelected }

        phase = .importing
        errorMessage = nil

        do {
            let feeCategoryID = categories.first { $0.name == "手续费与损耗" && $0.kind == .expense }?.id
            var receiptPaths: [String: String] = [:]

            for document in documents {
                guard let image = document.images.first else { continue }
                let ext = document.localURL.pathExtension.lowercased()
                guard ext == "pdf" || Self.isImageExtension(ext) else { continue }
                if receiptPaths[document.fileName] == nil {
                    receiptPaths[document.fileName] = try receipts.save(data: image.data, fileExtension: "jpg")
                }
            }

            let activeAccounts = accounts.filter { !$0.archived }
            var accountIDByName: [String: String] = [:]
            var accountIDs = Set(activeAccounts.map(\.id))
            var accountCurrencyByID: [String: String] = [:]
            for account in activeAccounts {
                accountIDByName[Self.nameKey(account.name)] = account.id
                accountCurrencyByID[account.id] = account.currency
            }
            var categoryIDByKey: [String: String] = [:]
            for category in categories {
                categoryIDByKey[Self.categoryKey(name: category.name, kind: category.kind)] = category.id
            }

            func plannedAccountKey(id: String?, name: String) -> String? {
                if let id, !id.isEmpty, accountIDs.contains(id) { return "id:\(id)" }
                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return nil }
                let key = Self.nameKey(trimmed)
                if let existing = accountIDByName[key] { return "id:\(existing)" }
                return "name:\(key)"
            }

            func displayAccountName(id: String?, fallback: String) -> String {
                if let id, let account = activeAccounts.first(where: { $0.id == id }) {
                    return account.name
                }
                let trimmed = fallback.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? (id ?? "") : trimmed
            }

            // Validate every selected row before creating any accounts or categories,
            // so an invalid transfer cannot leave newly created entities behind.
            var plans: [(proposal: AIProposedTransaction, amount: Decimal)] = []
            for proposal in selected {
                guard let amount = proposal.amount, amount > 0 else {
                    throw AIImportError.invalidProposal(AppLocalization.string("金额无效"))
                }
                guard let sourceKey = plannedAccountKey(
                    id: proposal.accountID,
                    name: proposal.accountName
                ) else {
                    throw AIImportError.invalidProposal(AppLocalization.string("缺少账户"))
                }
                if proposal.kind == .transfer {
                    guard let destinationKey = plannedAccountKey(
                        id: proposal.destinationAccountID,
                        name: proposal.destinationAccountName
                    ) else {
                        throw AIImportError.invalidProposal(AppLocalization.string("缺少转入账户"))
                    }
                    if sourceKey == destinationKey {
                        let name = displayAccountName(id: proposal.accountID, fallback: proposal.accountName)
                        throw AIImportError.invalidProposal(
                            AppLocalization.format("转账的转出账户和转入账户相同：%@", name)
                        )
                    }
                }
                plans.append((proposal, amount))
            }

            func resolveAccountID(_ id: String?, name: String, currency: String) async throws -> String? {
                if let id, !id.isEmpty, accountIDs.contains(id) { return id }
                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return nil }
                let key = Self.nameKey(trimmed)
                if let existing = accountIDByName[key] { return existing }
                let normalizedCurrency = currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                let accountCurrency = normalizedCurrency.isEmpty ? "CNY" : normalizedCurrency
                let newID = try await store.createAccount(AccountDraft(
                    name: trimmed,
                    type: Self.inferredAccountType(from: trimmed),
                    currency: accountCurrency
                ))
                accountIDByName[key] = newID
                accountIDs.insert(newID)
                accountCurrencyByID[newID] = accountCurrency
                return newID
            }

            func resolveCategoryID(_ id: String?, name: String, kind: CategoryKind) async throws -> String? {
                if let id, !id.isEmpty, categories.contains(where: { $0.id == id }) { return id }
                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return nil }
                let key = Self.categoryKey(name: trimmed, kind: kind)
                if let existing = categoryIDByKey[key] { return existing }
                let newID = try await store.createCategory(name: trimmed, kind: kind)
                categoryIDByKey[key] = newID
                return newID
            }

            var inputs: [NewTransaction] = []
            for (proposal, amount) in plans {
                let paymentMethod = proposal.paymentMethod.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let accountID = try await resolveAccountID(
                    proposal.accountID,
                    name: proposal.accountName,
                    currency: proposal.currency
                ) else {
                    throw AIImportError.invalidProposal(AppLocalization.string("缺少账户"))
                }

                if proposal.kind == .transfer {
                    let rawDestinationCurrency = proposal.destinationCurrency
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .uppercased()
                    let destinationCurrency = rawDestinationCurrency.isEmpty
                        ? proposal.currency.uppercased()
                        : rawDestinationCurrency
                    guard let destinationID = try await resolveAccountID(
                        proposal.destinationAccountID,
                        name: proposal.destinationAccountName,
                        currency: destinationCurrency
                    ), destinationID != accountID else {
                        throw AIImportError.invalidProposal(AppLocalization.string("缺少转入账户"))
                    }
                    let destinationAmount = proposal.destinationAmount ?? amount
                    let rate = amount > 0 ? destinationAmount / amount : 0
                    inputs.append(NewTransaction(
                        kind: .transfer,
                        status: .confirmed,
                        accountID: accountID,
                        destinationAccountID: destinationID,
                        amount: amount,
                        destinationAmount: destinationAmount,
                        currency: proposal.currency,
                        destinationCurrency: accountCurrencyByID[destinationID] ?? destinationCurrency,
                        exchangeRate: rate,
                        occurredAt: proposal.occurredAt,
                        note: proposal.note,
                        receiptPath: receiptPaths[proposal.sourceFile],
                        feeAmount: proposal.feeAmount,
                        feeCategoryID: feeCategoryID,
                        paymentMethod: paymentMethod
                    ))
                    continue
                }

                let categoryKind: CategoryKind = proposal.kind == .income ? .income : .expense
                let categoryID = try await resolveCategoryID(
                    proposal.categoryID,
                    name: proposal.categoryName,
                    kind: categoryKind
                )
                inputs.append(NewTransaction(
                    kind: proposal.kind,
                    status: .confirmed,
                    accountID: accountID,
                    categoryID: categoryID,
                    amount: amount,
                    currency: proposal.currency,
                    occurredAt: proposal.occurredAt,
                    note: proposal.note,
                    receiptPath: receiptPaths[proposal.sourceFile],
                    paymentMethod: paymentMethod
                ))
            }

            guard inputs.count == plans.count else {
                throw AIImportError.invalidProposal(AppLocalization.string("部分流水未能生成"))
            }
            let count = try await store.importTransactions(inputs)

            completionMessage = AppLocalization.format("已导入 %lld 条流水", count)
            proposals = []
            questions = []
            summary = ""
            files = []
            documents = []
            phase = .completed
            cleanupDirectory()
            return count
        } catch {
            phase = .failed
            errorMessage = error.localizedDescription
            throw error
        }
    }

    private static func nameKey(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func categoryKey(name: String, kind: CategoryKind) -> String {
        "\(kind.rawValue)|\(nameKey(name))"
    }

    private static func inferredAccountType(from name: String) -> AccountType {
        if name.contains("现金") { return .cash }
        if name.contains("微信") || name.contains("支付宝") || name.contains("零钱") || name.contains("钱包") {
            return .ewallet
        }
        if name.contains("虚拟") { return .virtualCard }
        if name.contains("U卡") || name.contains("U 卡") { return .uCard }
        let bankKeywords = ["银行", "银行卡", "信用卡", "储蓄卡", "借记卡", "工资卡"]
        if bankKeywords.contains(where: { name.contains($0) }) { return .bank }
        return .other
    }

    private static func isImageExtension(_ ext: String) -> Bool {
        ["png", "jpg", "jpeg", "heic", "heif", "gif", "webp", "tiff", "bmp"].contains(ext)
    }

    // MARK: - Lifecycle

    func reset() {
        task?.cancel()
        task = nil
        agent = nil
        phase = .idle
        files = []
        documents = []
        questions = []
        answers = [:]
        proposals = []
        summary = ""
        warnings = []
        errorMessage = nil
        progressText = nil
        completionMessage = nil
        mode = .tools
        cleanupDirectory()
    }

    private func cleanupDirectory() {
        if let sessionDirectory {
            try? FileManager.default.removeItem(at: sessionDirectory)
        }
        sessionDirectory = nil
    }
}
