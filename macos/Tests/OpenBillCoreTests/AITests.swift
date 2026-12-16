import Foundation
import Testing
@testable import OpenBillCore

// MARK: - Stubs

final class StubURLProtocol: URLProtocol {
    static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        // URLSession 会把 httpBody 转成 httpBodyStream 再交给 URLProtocol，
        // 这里还原成 httpBody，方便测试断言请求体。
        var captured = request
        if captured.httpBody == nil, let stream = captured.httpBodyStream {
            captured.httpBody = Self.readAll(stream)
        }
        do {
            let (response, data) = try handler(captured)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}

    private static func readAll(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }
}

actor StubChatClient: AIChatCompleting {
    private var responses: [AIChatResponse]
    private(set) var requests: [[AIChatMessage]] = []

    init(_ responses: [AIChatResponse]) {
        self.responses = responses
    }

    func complete(
        messages: [AIChatMessage],
        tools: [AIToolDefinition]?,
        jsonMode: Bool
    ) async throws -> AIChatResponse {
        requests.append(messages)
        guard !responses.isEmpty else { throw AIError.invalidResponse("没有更多桩响应") }
        return responses.removeFirst()
    }

    func recordedRequests() -> [[AIChatMessage]] { requests }
}

/// Returns plain JSON content even when tools are offered, like some
/// OpenAI-compatible gateways that ignore tool_choice.
actor PlainJSONClient: AIChatCompleting {
    private(set) var calls = 0
    private(set) var requests: [[AIChatMessage]] = []

    func complete(
        messages: [AIChatMessage],
        tools: [AIToolDefinition]?,
        jsonMode: Bool
    ) async throws -> AIChatResponse {
        calls += 1
        requests.append(messages)
        if calls == 1 {
            return AIChatResponse(content: """
            {"questions":[{"id":"q1","question":"哪个账户？","options":["微信零钱"]}],"transactions":[]}
            """)
        }
        return AIChatResponse(content: """
        {"questions":[],"transactions":[{"kind":"expense","date":"2026-06-01","amount":"9",
        "account":"微信零钱","category":"餐饮","note":"早餐"}],"summary":"ok"}
        """)
    }

    func recordedRequests() -> [[AIChatMessage]] { requests }
}

actor FallbackClient: AIChatCompleting {
    private(set) var calls = 0
    let json: String

    init(json: String) {
        self.json = json
    }

    func complete(
        messages: [AIChatMessage],
        tools: [AIToolDefinition]?,
        jsonMode: Bool
    ) async throws -> AIChatResponse {
        calls += 1
        if tools != nil { throw AIError.toolsUnsupported }
        return AIChatResponse(content: json)
    }

    func callCount() -> Int { calls }
}

struct StubSearcher: AILedgerSearching {
    var items: [TransactionItem] = []

    func recentTransactions(limit: Int) async throws -> [TransactionItem] {
        Array(items.prefix(limit))
    }
}

private func makeContext() -> AILedgerContext {
    let account = Account(
        id: "a1",
        name: "微信零钱",
        type: .ewallet,
        currency: "CNY",
        initialBalance: 0,
        color: "#fff",
        archived: false,
        createdAt: Date(),
        balance: 0
    )
    let food = LedgerCategory(id: "c1", name: "餐饮", kind: .expense, icon: "utensils", builtIn: true)
    let other = LedgerCategory(id: "c2", name: "其他支出", kind: .expense, icon: "circle", builtIn: true)
    let salary = LedgerCategory(id: "c3", name: "工资", kind: .income, icon: "wallet", builtIn: true)
    return AILedgerContext(
        accounts: [account],
        categories: [food, other, salary],
        baseCurrency: "CNY",
        locale: "zh-CN",
        recentTransactions: []
    )
}

private func makeDocument() -> ExtractedDocument {
    ExtractedDocument(
        fileName: "bill.csv",
        text: "日期,金额,备注\n2026-06-01,12.00,午饭\n",
        localURL: URL(fileURLWithPath: "/tmp/bill.csv")
    )
}

// MARK: - Client

@Suite("AI client", .serialized)
struct AIClientTests {
    private func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    @Test func encodesRequestAndDecodesToolCall() async throws {
        var captured: URLRequest?
        StubURLProtocol.handler = { request in
            captured = request
            let body = """
            {
              "choices": [{
                "message": {
                  "content": "稍等",
                  "tool_calls": [{
                    "id": "call_1",
                    "type": "function",
                    "function": {"name": "ask_user", "arguments": "{\\"questions\\":[]}"}
                  }]
                },
                "finish_reason": "tool_calls"
              }]
            }
            """
            return (
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                Data(body.utf8)
            )
        }
        defer { StubURLProtocol.handler = nil }

        let config = AIConfiguration(
            baseURL: "https://example.com/v1/",
            model: "test-model",
            apiKey: "secret"
        )
        let client = OpenAICompatibleClient(configuration: config, session: makeSession())
        let response = try await client.complete(
            messages: [.system("system"), .user("账单")],
            tools: [AIToolDefinition(name: "ask_user", description: "问", parametersJSON: "{\"type\":\"object\"}")],
            jsonMode: false
        )

        #expect(response.content == "稍等")
        #expect(response.toolCalls.count == 1)
        #expect(response.toolCalls.first?.name == "ask_user")
        #expect(response.finishReason == "tool_calls")

        let request = try #require(captured)
        #expect(request.url?.absoluteString == "https://example.com/v1/chat/completions")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer secret")
        let body = try #require(request.httpBody)
        let object = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(object["model"] as? String == "test-model")
        #expect((object["messages"] as? [[String: Any]])?.count == 2)
        #expect(object["tools"] != nil)
    }

    @Test func normalizesBaseURLs() {
        #expect(
            AIConfiguration(baseURL: "https://example.com/v1/", model: "m", apiKey: "k")
                .chatCompletionsURL?.absoluteString
                == "https://example.com/v1/chat/completions"
        )
        #expect(
            AIConfiguration(baseURL: "https://example.com/v1/chat/completions", model: "m", apiKey: "k")
                .chatCompletionsURL?.absoluteString
                == "https://example.com/v1/chat/completions"
        )
        #expect(AIConfiguration(baseURL: "ftp://example.com/v1", model: "m", apiKey: "k").chatCompletionsURL == nil)
        #expect(AIConfiguration(baseURL: "", model: "m", apiKey: "k").chatCompletionsURL == nil)
        #expect(
            AIConfiguration(baseURL: "http://127.0.0.1:3425/v1", model: "m", apiKey: "k")
                .usesInsecureRemoteHTTP == false
        )
        #expect(
            AIConfiguration(baseURL: "http://example.com/v1", model: "m", apiKey: "k")
                .usesInsecureRemoteHTTP == true
        )
    }

    @Test func retriesWithASmallerTokenLimit() async throws {
        var bodies: [Data] = []
        var calls = 0
        StubURLProtocol.handler = { request in
            calls += 1
            bodies.append(request.httpBody ?? Data())
            if calls == 1 {
                let body = #"{"error":{"message":"max_tokens is too large for this model"}}"#
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 400, httpVersion: nil, headerFields: nil)!,
                    Data(body.utf8)
                )
            }
            let body = #"{"choices":[{"message":{"content":"ok"}}]}"#
            return (
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                Data(body.utf8)
            )
        }
        defer { StubURLProtocol.handler = nil }

        let config = AIConfiguration(baseURL: "https://example.com/v1", model: "m", apiKey: "k")
        let client = OpenAICompatibleClient(configuration: config, session: makeSession())
        let response = try await client.complete(messages: [.user("hi")], tools: nil, jsonMode: false)
        #expect(response.content == "ok")
        #expect(bodies.count == 2)

        let first = try JSONSerialization.jsonObject(with: bodies[0]) as? [String: Any]
        #expect(first?["max_tokens"] as? Int == 32_768)
        let second = try JSONSerialization.jsonObject(with: bodies[1]) as? [String: Any]
        #expect(second?["max_completion_tokens"] as? Int == 32_768)
        #expect(second?["max_tokens"] == nil)
    }

    @Test func encodesImagesAsDataURLs() async throws {
        var capturedBody: Data?
        StubURLProtocol.handler = { request in
            capturedBody = request.httpBody
            let body = #"{"choices":[{"message":{"content":"ok"}}]}"#
            return (
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                Data(body.utf8)
            )
        }
        defer { StubURLProtocol.handler = nil }

        let config = AIConfiguration(baseURL: "https://example.com/v1", model: "m", apiKey: "k")
        let client = OpenAICompatibleClient(configuration: config, session: makeSession())
        _ = try await client.complete(
            messages: [.user("看图", images: [AIImage(data: Data([1, 2, 3]))])],
            tools: nil,
            jsonMode: false
        )

        let body = try #require(capturedBody)
        let object = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        let messages = try #require(object["messages"] as? [[String: Any]])
        let content = try #require(messages.first?["content"] as? [[String: Any]])
        #expect(content.first?["type"] as? String == "text")
        let image = try #require(content.last?["image_url"] as? [String: Any])
        #expect((image["url"] as? String)?.hasPrefix("data:image/jpeg;base64,") == true)
    }

    @Test func mapsUnsupportedTools() async throws {
        StubURLProtocol.handler = { request in
            let body = #"{"error":{"message":"tools are not supported by this model"}}"#
            return (
                HTTPURLResponse(url: request.url!, statusCode: 400, httpVersion: nil, headerFields: nil)!,
                Data(body.utf8)
            )
        }
        defer { StubURLProtocol.handler = nil }

        let config = AIConfiguration(baseURL: "https://example.com/v1", model: "m", apiKey: "k")
        let client = OpenAICompatibleClient(configuration: config, session: makeSession())
        await #expect(throws: AIError.toolsUnsupported) {
            try await client.complete(
                messages: [.user("hi")],
                tools: [AIToolDefinition(name: "ask_user", description: "问", parametersJSON: "{}")],
                jsonMode: false
            )
        }
    }
}

// MARK: - Agent

@Suite("AI agent")
struct AIAgentTests {
    @Test func asksQuestionsThenProposes() async throws {
        let ask = AIChatResponse(
            content: "",
            toolCalls: [AIToolCall(
                id: "call_1",
                name: "ask_user",
                arguments: #"{"questions":[{"id":"q1","question":"这笔用哪个账户？","options":["微信零钱"]}]}"#
            )]
        )
        let propose = AIChatResponse(
            content: "",
            toolCalls: [AIToolCall(
                id: "call_2",
                name: "propose_transactions",
                arguments: """
                {"transactions":[{
                  "kind":"expense","date":"2026-06-01","amount":"12.00","currency":"CNY",
                  "account":"微信零钱","category":"餐饮","note":"午饭","source_file":"bill.csv",
                  "external_id":"wx-1","confidence":0.9
                }],"summary":"识别到 1 条"}
                """
            )]
        )
        let finish = AIChatResponse(
            content: "",
            toolCalls: [AIToolCall(
                id: "call_3",
                name: "finish",
                arguments: #"{"summary":"已完成"}"#
            )]
        )

        let client = StubChatClient([ask, propose, finish])
        let agent = AIAgent(
            client: client,
            context: makeContext(),
            searcher: StubSearcher(),
            prefersImages: true
        )
        let first = try await agent.start(documents: [makeDocument()])
        #expect(first.needsAnswers)
        #expect(first.questions.count == 1)
        #expect(first.questions.first?.options == ["微信零钱"])

        let second = try await agent.answer(["q1": "微信零钱"])
        #expect(!second.needsAnswers)
        #expect(second.proposals.count == 1)
        let proposal = try #require(second.proposals.first)
        #expect(proposal.accountID == "a1")
        #expect(proposal.categoryID == "c1")
        #expect(proposal.amount == Decimal(string: "12"))
        #expect(proposal.canImport)

        let requests = await client.recordedRequests()
        #expect(requests.count == 3)
        let answerMessage = try #require(requests[1].last)
        #expect(answerMessage.role == .tool)
        #expect(answerMessage.text.contains("微信零钱"))
    }

    @Test func accumulatesBatchedProposalsAndSkipsRepeatedIDs() async throws {
        func propose(_ id: String, _ externalID: String) -> AIChatResponse {
            AIChatResponse(
                content: "",
                toolCalls: [AIToolCall(
                    id: id,
                    name: "propose_transactions",
                    arguments: """
                    {"transactions":[{
                      "kind":"expense","date":"2026-06-01","amount":"10","currency":"CNY",
                      "account":"微信零钱","category":"餐饮","note":"测试","external_id":"\(externalID)"
                    }]}
                    """
                )]
            )
        }

        let finish = AIChatResponse(
            content: "",
            toolCalls: [AIToolCall(
                id: "finish",
                name: "finish",
                arguments: #"{"summary":"完成"}"#
            )]
        )
        let client = StubChatClient([
            propose("b1", "wx-1"),
            propose("b2", "wx-1"),
            propose("b3", "wx-2"),
            finish
        ])
        let agent = AIAgent(
            client: client,
            context: makeContext(),
            searcher: StubSearcher()
        )
        let result = try await agent.start(documents: [makeDocument()])
        #expect(result.proposals.count == 2)
        #expect(result.proposals.map(\.externalID) == ["wx-1", "wx-2"])
        #expect(await client.recordedRequests().count == 4)
    }

    @Test func answersJSONQuestionsWithoutFakeToolMessage() async throws {
        let client = PlainJSONClient()
        let agent = AIAgent(
            client: client,
            context: makeContext(),
            searcher: StubSearcher()
        )
        let first = try await agent.start(documents: [makeDocument()])
        #expect(first.needsAnswers)
        #expect(first.questions.first?.id == "q1")

        let second = try await agent.answer(["q1": "微信零钱"])
        #expect(second.proposals.count == 1)
        #expect(second.proposals.first?.accountID == "a1")

        let requests = await client.recordedRequests()
        let last = try #require(requests.last?.last)
        #expect(last.role == .user)
        #expect(last.text.contains("微信零钱"))
    }

    @Test func fallsBackToJSONWhenToolsAreUnsupported() async throws {
        let json = """
        {
          "questions": [],
          "transactions": [{
            "kind": "expense", "date": "2026-06-01", "amount": "35.50", "currency": "CNY",
            "account": "微信零钱", "category": "餐饮", "note": "晚饭", "confidence": 0.8
          }],
          "summary": "识别到 1 条"
        }
        """
        let client = FallbackClient(json: json)
        let agent = AIAgent(
            client: client,
            context: makeContext(),
            searcher: StubSearcher()
        )
        let result = try await agent.start(documents: [makeDocument()])
        #expect(result.mode == .json)
        #expect(result.proposals.count == 1)
        #expect(result.proposals.first?.amount == Decimal(string: "35.5"))
        #expect(await client.callCount() == 2)
    }

    @Test func validatesAmountsAccountsAndDuplicates() throws {
        let context = makeContext()
        let duplicate = TransactionItem(
            id: "t1",
            kind: .expense,
            status: .confirmed,
            accountID: "a1",
            accountName: "微信零钱",
            destinationAccountID: nil,
            destinationAccountName: "",
            categoryID: "c1",
            categoryName: "餐饮",
            amount: 12,
            destinationAmount: 0,
            currency: "CNY",
            destinationCurrency: "",
            exchangeRate: 0,
            occurredAt: AIDateParser.parse("2026-06-01") ?? Date(),
            note: "午饭",
            receiptPath: nil,
            linkedTransactionID: nil
        )
        var withDuplicate = context
        withDuplicate.recentTransactions = [duplicate]

        let raw: [[String: Any]] = [[
            "kind": "expense",
            "date": "2026-06-01",
            "amount": 1234.5,
            "account": "微信零钱（CNY）",
            "category": "餐饮（支出）",
            "note": "午饭"
        ], [
            "kind": "transfer",
            "date": "2026-06-02",
            "amount": "100",
            "account": "微信零钱",
            "destination_account": "不存在的卡",
            "note": "转账"
        ], [
            "kind": "expense",
            "date": "2026-06-03",
            "amount": "10",
            "account": "未知账户",
            "category": "餐饮",
            "note": ""
        ]]

        let parsed = AIAgent.parseTransactions(from: raw, context: context, defaultSource: "bill.csv")
        #expect(parsed.count == 3)
        #expect(parsed[0].amount == Decimal(string: "1234.5"))
        #expect(parsed[0].accountID == "a1")
        #expect(parsed[0].categoryID == "c1")
        #expect(parsed[0].canImport)
        #expect(parsed[1].canImport)
        #expect(parsed[1].warnings.contains(where: { $0.contains("将新建转入账户") }))
        #expect(parsed[2].canImport)
        #expect(parsed[2].warnings.contains(where: { $0.contains("将新建账户") }))
        let missingAccount = AIAgent.parseTransactions(
            from: [["kind": "expense", "date": "2026-06-03", "amount": "10", "account": "", "category": "餐饮"]],
            context: context,
            defaultSource: "bill.csv"
        )
        #expect(missingAccount.first?.canImport == false)
        #expect(missingAccount.first?.blockingIssues.contains("缺少账户") == true)

        let duplicated = AIAgent.parseTransactions(
            from: [["kind": "expense", "date": "2026-06-01", "amount": "12", "account": "微信零钱", "category": "餐饮", "note": "午饭"]],
            context: withDuplicate,
            defaultSource: "bill.csv"
        )
        #expect(duplicated.first?.warnings.contains(where: { $0.contains("疑似重复") }) == true)
    }
}

// MARK: - Credentials

@Suite("AI credentials")
struct AICredentialStoreTests {
    @Test func savesAndReadsKeyWithoutKeychain() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("openbill-ai-credentials-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        #expect(AICredentialStore.read(from: directory) == nil)
        try AICredentialStore.save("sk-test", in: directory)
        #expect(AICredentialStore.read(from: directory) == "sk-test")

        let attributes = try FileManager.default.attributesOfItem(
            atPath: AICredentialStore.fileURL(in: directory).path
        )
        let permissions = (attributes[.posixPermissions] as? NSNumber)?.intValue
        #expect(permissions == 0o600)

        try AICredentialStore.save("", in: directory)
        #expect(AICredentialStore.read(from: directory) == nil)
    }

    @Test func requiresADataDirectory() {
        #expect(AICredentialStore.read(from: nil) == nil)
        #expect(throws: AICredentialStore.StoreError.self) {
            try AICredentialStore.save("sk-test", in: nil)
        }
    }
}

// MARK: - Documents

@Suite("AI documents")
struct AIDocumentTests {
    private func tempDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("openbill-ai-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func extractsUTF8AndGB18030Text() throws {
        let directory = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let utf8 = directory.appendingPathComponent("utf8.csv")
        try "日期,金额\n2026-06-01,12\n".write(to: utf8, atomically: true, encoding: .utf8)
        let utf8Doc = try DocumentExtractor().extract(url: utf8)
        #expect(utf8Doc.text.contains("2026-06-01"))

        let gb = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
            )
        )
        let gbURL = directory.appendingPathComponent("gb.csv")
        let data = try #require("日期,金额\n2026-06-01,12\n".data(using: gb))
        try data.write(to: gbURL)
        let gbDoc = try DocumentExtractor().extract(url: gbURL)
        #expect(gbDoc.text.contains("日期"))
    }

    @Test func extractsMinimalXLSX() throws {
        let directory = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let package = directory.appendingPathComponent("package", isDirectory: true)
        let sheets = package.appendingPathComponent("xl/worksheets", isDirectory: true)
        try FileManager.default.createDirectory(at: sheets, withIntermediateDirectories: true)

        let shared = """
        <?xml version="1.0" encoding="UTF-8"?>
        <sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
          <si><t>日期</t></si><si><t>金额</t></si><si><t>2026-06-01</t></si><si><t>时间</t></si>
        </sst>
        """
        try shared.write(to: package.appendingPathComponent("xl/sharedStrings.xml"), atomically: true, encoding: .utf8)

        let sheet = """
        <?xml version="1.0" encoding="UTF-8"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
          <sheetData>
            <row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c><c r="C1" t="s"><v>3</v></c></row>
            <row r="2"><c r="A2" t="s"><v>2</v></c><c r="B2"><v>12.5</v></c><c r="C2"><v>45123</v></c></row>
          </sheetData>
        </worksheet>
        """
        try sheet.write(to: sheets.appendingPathComponent("sheet1.xml"), atomically: true, encoding: .utf8)

        let xlsx = directory.appendingPathComponent("bill.xlsx")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.arguments = ["-q", "-r", xlsx.path, "xl"]
        process.currentDirectoryURL = package
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)

        let text = try XLSXReader.read(url: xlsx)
        #expect(text.contains("日期\t金额"))
        #expect(text.contains("2026-06-01\t12.5"))
        #expect(text.contains("2023-07-16"))
    }

    @Test func rejectsOversizedFiles() throws {
        let directory = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("big.txt")
        try Data(repeating: 0, count: 1024).write(to: file)

        let extractor = DocumentExtractor(maxFileSize: 10)
        #expect(throws: DocumentExtractor.DocumentError.self) {
            try extractor.extract(url: file)
        }
    }
}
