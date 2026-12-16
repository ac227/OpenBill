import Foundation

// MARK: - Configuration

public struct AIConfiguration: Sendable, Equatable {
    public var baseURL: String
    public var model: String
    public var apiKey: String
    public var sendImages: Bool

    public init(
        baseURL: String = "",
        model: String = "",
        apiKey: String = "",
        sendImages: Bool = true
    ) {
        self.baseURL = baseURL
        self.model = model
        self.apiKey = apiKey
        self.sendImages = sendImages
    }

    public var isConfigured: Bool {
        !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Accepts either a base URL (`https://host/v1`) or the full endpoint.
    public var chatCompletionsURL: URL? {
        var raw = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        while raw.hasSuffix("/") { raw.removeLast() }
        let full = raw.lowercased().hasSuffix("/chat/completions")
            ? raw
            : raw + "/chat/completions"
        guard let url = URL(string: full),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host?.isEmpty == false else {
            return nil
        }
        return url
    }

    /// True only for plain HTTP endpoints outside the local machine/LAN,
    /// where the app can warn about plaintext transmission.
    public var usesInsecureRemoteHTTP: Bool {
        guard let url = URL(string: baseURL.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "http",
              let host = url.host?.lowercased() else { return false }
        if host == "localhost" || host == "::1" || host.hasSuffix(".local") { return false }
        let parts = host.split(separator: ".").compactMap { Int($0) }
        if parts.count == 4 {
            if parts[0] == 127 || parts[0] == 10 { return false }
            if parts[0] == 192 && parts[1] == 168 { return false }
            if parts[0] == 172 && (16...31).contains(parts[1]) { return false }
            if parts[0] == 169 && parts[1] == 254 { return false }
        }
        return true
    }
}

// MARK: - Wire models

public struct AIImage: Sendable, Equatable {
    public var data: Data
    public var mimeType: String

    public init(data: Data, mimeType: String = "image/jpeg") {
        self.data = data
        self.mimeType = mimeType
    }
}

public struct AIToolCall: Sendable, Equatable {
    public var id: String
    public var name: String
    public var arguments: String

    public init(id: String, name: String, arguments: String) {
        self.id = id
        self.name = name
        self.arguments = arguments
    }
}

public struct AIChatMessage: Sendable, Equatable {
    public enum Role: String, Sendable {
        case system
        case user
        case assistant
        case tool
    }

    public var role: Role
    public var text: String
    public var images: [AIImage]
    public var toolCalls: [AIToolCall]
    public var toolCallID: String?

    public init(
        role: Role,
        text: String = "",
        images: [AIImage] = [],
        toolCalls: [AIToolCall] = [],
        toolCallID: String? = nil
    ) {
        self.role = role
        self.text = text
        self.images = images
        self.toolCalls = toolCalls
        self.toolCallID = toolCallID
    }

    public static func system(_ text: String) -> AIChatMessage {
        AIChatMessage(role: .system, text: text)
    }

    public static func user(_ text: String, images: [AIImage] = []) -> AIChatMessage {
        AIChatMessage(role: .user, text: text, images: images)
    }

    public static func assistant(text: String, toolCalls: [AIToolCall] = []) -> AIChatMessage {
        AIChatMessage(role: .assistant, text: text, toolCalls: toolCalls)
    }

    public static func tool(_ text: String, callID: String) -> AIChatMessage {
        AIChatMessage(role: .tool, text: text, toolCallID: callID)
    }
}

public struct AIToolDefinition: Sendable, Equatable {
    public var name: String
    public var description: String
    public var parametersJSON: String

    public init(name: String, description: String, parametersJSON: String) {
        self.name = name
        self.description = description
        self.parametersJSON = parametersJSON
    }
}

public struct AIChatResponse: Sendable, Equatable {
    public var content: String
    public var toolCalls: [AIToolCall]
    public var finishReason: String?

    public init(content: String, toolCalls: [AIToolCall] = [], finishReason: String? = nil) {
        self.content = content
        self.toolCalls = toolCalls
        self.finishReason = finishReason
    }
}

// MARK: - Agent output

public struct AIQuestion: Identifiable, Sendable, Hashable {
    public var id: String
    public var prompt: String
    public var options: [String]
    public var allowCustom: Bool
    public var answer: String?

    public init(
        id: String,
        prompt: String,
        options: [String] = [],
        allowCustom: Bool = true,
        answer: String? = nil
    ) {
        self.id = id
        self.prompt = prompt
        self.options = options
        self.allowCustom = allowCustom
        self.answer = answer
    }
}

public struct AIProposedTransaction: Identifiable, Sendable, Hashable {
    public var id: String
    public var kind: TransactionKind
    public var occurredAt: Date
    public var amountText: String
    public var currency: String
    public var accountID: String
    public var accountName: String
    public var categoryID: String?
    public var categoryName: String
    public var destinationAccountID: String?
    public var destinationAccountName: String
    public var destinationAmountText: String
    public var destinationCurrency: String
    public var feeText: String
    public var paymentMethod: String
    public var note: String
    public var sourceFile: String
    /// Bill-provided transaction/order number, used to avoid duplicates when
    /// the model submits a large bill in several batches.
    public var externalID: String
    public var confidence: Double
    public var warnings: [String]
    public var isIncluded: Bool

    public init(
        id: String = UUID().uuidString,
        kind: TransactionKind = .expense,
        occurredAt: Date = Date(),
        amountText: String = "",
        currency: String = "CNY",
        accountID: String = "",
        accountName: String = "",
        categoryID: String? = nil,
        categoryName: String = "",
        destinationAccountID: String? = nil,
        destinationAccountName: String = "",
        destinationAmountText: String = "",
        destinationCurrency: String = "",
        feeText: String = "0",
        paymentMethod: String = "",
        note: String = "",
        sourceFile: String = "",
        externalID: String = "",
        confidence: Double = 0.7,
        warnings: [String] = [],
        isIncluded: Bool = true
    ) {
        self.id = id
        self.kind = kind
        self.occurredAt = occurredAt
        self.amountText = amountText
        self.currency = currency
        self.accountID = accountID
        self.accountName = accountName
        self.categoryID = categoryID
        self.categoryName = categoryName
        self.destinationAccountID = destinationAccountID
        self.destinationAccountName = destinationAccountName
        self.destinationAmountText = destinationAmountText
        self.destinationCurrency = destinationCurrency
        self.feeText = feeText
        self.paymentMethod = paymentMethod
        self.note = note
        self.sourceFile = sourceFile
        self.externalID = externalID
        self.confidence = confidence
        self.warnings = warnings
        self.isIncluded = isIncluded
    }

    public var amount: Decimal? {
        AIAmount.parse(amountText)
    }

    public var destinationAmount: Decimal? {
        AIAmount.parse(destinationAmountText)
    }

    public var feeAmount: Decimal {
        AIAmount.parse(feeText) ?? 0
    }

    /// Problems that must be fixed before the row can be imported.
    public var blockingIssues: [String] {
        var issues: [String] = []
        guard let amount, amount > 0 else {
            issues.append(AppLocalization.string("金额无效"))
            return issues
        }
        if accountID.isEmpty,
           accountName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            issues.append(AppLocalization.string("缺少账户"))
        }
        if kind == .transfer {
            let destinationName = destinationAccountName.trimmingCharacters(in: .whitespacesAndNewlines)
            if (destinationAccountID ?? "").isEmpty, destinationName.isEmpty {
                issues.append(AppLocalization.string("缺少转入账户"))
            }
            if let destinationAmount, destinationAmount < 0 {
                issues.append(AppLocalization.string("到账金额无效"))
            }
        }
        return issues
    }

    public var canImport: Bool { blockingIssues.isEmpty }

    public var statusColor: ProposalStatus {
        if !canImport { return .error }
        if !warnings.isEmpty || confidence < 0.55 { return .warning }
        return .normal
    }
}

public enum ProposalStatus: Sendable {
    case normal
    case warning
    case error
}

// MARK: - Ledger context

public struct AILedgerContext: Sendable {
    public var accounts: [Account]
    public var categories: [LedgerCategory]
    public var baseCurrency: String
    public var locale: String
    public var recentTransactions: [TransactionItem]
    public var today: Date

    public init(
        accounts: [Account],
        categories: [LedgerCategory],
        baseCurrency: String,
        locale: String,
        recentTransactions: [TransactionItem],
        today: Date = Date()
    ) {
        self.accounts = accounts
        self.categories = categories
        self.baseCurrency = baseCurrency
        self.locale = locale
        self.recentTransactions = recentTransactions
        self.today = today
    }
}

public protocol AILedgerSearching: Sendable {
    func recentTransactions(limit: Int) async throws -> [TransactionItem]
}

extension LedgerStore: AILedgerSearching {
    public func recentTransactions(limit: Int) async throws -> [TransactionItem] {
        try await transactions(.init(limit: limit))
    }
}

// MARK: - Files

public struct ExtractedDocument: Sendable {
    public var fileName: String
    public var text: String
    public var images: [AIImage]
    public var warnings: [String]
    public var localURL: URL

    public init(
        fileName: String,
        text: String,
        images: [AIImage] = [],
        warnings: [String] = [],
        localURL: URL
    ) {
        self.fileName = fileName
        self.text = text
        self.images = images
        self.warnings = warnings
        self.localURL = localURL
    }
}

public struct AIAgentResult: Sendable {
    public var needsAnswers: Bool
    public var questions: [AIQuestion]
    public var proposals: [AIProposedTransaction]
    public var summary: String
    public var mode: AIAnalysisMode
    public var warnings: [String]

    public init(
        needsAnswers: Bool = false,
        questions: [AIQuestion] = [],
        proposals: [AIProposedTransaction] = [],
        summary: String = "",
        mode: AIAnalysisMode = .tools,
        warnings: [String] = []
    ) {
        self.needsAnswers = needsAnswers
        self.questions = questions
        self.proposals = proposals
        self.summary = summary
        self.mode = mode
        self.warnings = warnings
    }
}

public enum AIAnalysisMode: String, Sendable {
    case tools
    case json
}

// MARK: - Errors

public enum AIError: LocalizedError, Equatable {
    case notConfigured
    case invalidBaseURL
    case http(status: Int, message: String)
    case toolsUnsupported
    case imagesUnsupported
    case invalidResponse(String)
    case transport(String)

    public var errorDescription: String? {
        switch self {
        case .notConfigured:
            return AppLocalization.string("请先在设置中填写 Base URL、模型名和 API Key。")
        case .invalidBaseURL:
            return AppLocalization.string("Base URL 无效，请检查地址格式。")
        case .http(let status, let message):
            return AppLocalization.format("AI 服务返回 %lld：%@", status, message)
        case .toolsUnsupported:
            return AppLocalization.string("当前端点不支持工具调用，正在改用 JSON 模式。")
        case .imagesUnsupported:
            return AppLocalization.string("当前端点不支持图片输入，正在改用纯文本。")
        case .invalidResponse(let detail):
            return AppLocalization.format("AI 返回的内容无法解析：%@", detail)
        case .transport(let detail):
            return AppLocalization.format("无法连接 AI 服务：%@", detail)
        }
    }
}

// MARK: - Parsing helpers

public enum AIAmount {
    /// Parses amounts such as "¥1,234.50", "1 234,50" or "-12.30".
    public static func parse(_ raw: String) -> Decimal? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        text = text.replacingOccurrences(of: ",", with: "")
        text = text.replacingOccurrences(of: "，", with: "")
        text = text.replacingOccurrences(of: " ", with: "")
        text = text.replacingOccurrences(of: "¥", with: "")
        text = text.replacingOccurrences(of: "￥", with: "")
        text = text.replacingOccurrences(of: "$", with: "")
        text = text.replacingOccurrences(of: "€", with: "")
        text = text.replacingOccurrences(of: "£", with: "")
        text = text.replacingOccurrences(of: "元", with: "")
        return Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))
    }

    public static func string(from value: Decimal) -> String {
        var result = "\(value)"
        if result.hasSuffix(".0") { result.removeLast(2) }
        return result
    }
}

public enum AIDateParser {
    private static let formats = [
        "yyyy-MM-dd HH:mm:ss",
        "yyyy-MM-dd HH:mm",
        "yyyy-MM-dd",
        "yyyy/MM/dd HH:mm:ss",
        "yyyy/MM/dd",
        "yyyy年M月d日 HH:mm",
        "yyyy年M月d日",
        "M月d日",
        "MM-dd"
    ]

    public static func parse(_ raw: String?, relativeTo now: Date = Date()) -> Date? {
        guard let raw else { return nil }
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: text) { return date }
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: text) { return date }

        let calendar = Calendar(identifier: .gregorian)
        for format in formats {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = .current
            formatter.dateFormat = format
            if let date = formatter.date(from: text) {
                if format.contains("M月d日") || format.hasPrefix("MM-") {
                    var components = calendar.dateComponents([.month, .day], from: date)
                    components.year = calendar.component(.year, from: now)
                    if let merged = calendar.date(from: components) { return merged }
                }
                return date
            }
        }
        return nil
    }
}
