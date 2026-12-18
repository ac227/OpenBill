import AppKit
import OpenBillCore
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(AppState.self) private var state

    @ViewState private var baseCurrency = ""
    @ViewState private var locale = "zh-CN"
    @ViewState private var rateFrom = "USD"
    @ViewState private var rateTo = "CNY"
    @ViewState private var rateText = ""
    @ViewState private var savingSettings = false

    @ViewState private var exportingCSV = false
    @ViewState private var importingCSV = false
    @ViewState private var importingBackup = false
    @ViewState private var csvDocument: DataDocument?
    @ViewState private var statusMessage: String?
    @ViewState private var errorMessage: String?

    @ViewState private var aiBaseURL = ""
    @ViewState private var aiModel = ""
    @ViewState private var aiAPIKey = ""
    @ViewState private var aiSendImages = true
    @ViewState private var aiSaving = false
    @ViewState private var aiTesting = false
    @ViewState private var aiStatus: String?
    @ViewState private var aiError: String?

    @AppStorage(UpdatePreferences.enabledKey) private var checkForUpdatesEnabled = true

    private var base: String { state.baseCurrency }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Panel {
                VStack(alignment: .leading, spacing: 14) {
                    Text("显示与货币")
                        .font(.system(size: 15, weight: .bold))
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 6) {
                            FieldLabel("界面语言")
                            Picker("", selection: $locale) {
                                Text("简体中文").tag("zh-CN")
                                Text("English").tag("en")
                            }
                            .labelsHidden()
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            FieldLabel("基准币种")
                            CurrencyPicker(code: $baseCurrency)
                                .frame(width: 190)
                        }
                        Spacer()
                        Button {
                            Task { await saveSettings() }
                        } label: {
                            if savingSettings {
                                ProgressView().controlSize(.small)
                            } else {
                                Text("保存")
                            }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(savingSettings)
                    }
                    Text("仪表盘按基准币种汇总；账户余额始终按账户自身币种计算。")
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.secondaryText)
                }
            }

            Panel {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("汇率")
                            .font(.system(size: 15, weight: .bold))
                        Spacer()
                        Text("共 \(String(state.exchangeRates.count)) 条记录")
                            .font(.system(size: 10))
                            .foregroundStyle(Palette.tertiaryText)
                    }
                    Text("选择两种货币并填写 1 单位左侧货币兑换的右侧金额。报表按交易日前最近一条汇率折算；反向汇率也会自动使用。")
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.secondaryText)

                    HStack(spacing: 8) {
                        CurrencyPicker(code: $rateFrom)
                            .frame(width: 150)
                        Button {
                            swap(&rateFrom, &rateTo)
                        } label: {
                            Image(systemName: "arrow.left.arrow.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Palette.secondaryText)
                        }
                        .buttonStyle(.plain)
                        .help("交换两种货币")
                        CurrencyPicker(code: $rateTo)
                            .frame(width: 150)
                        Text("1 \(rateFrom) =")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Palette.secondaryText)
                        TextField("0.00", text: $rateText)
                            .textFieldStyle(.plain)
                            .fieldBackground()
                            .frame(width: 100)
                            .monospacedDigit()
                        Text(rateTo)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Palette.secondaryText)
                        Spacer()
                        Button {
                            Task { await addRate() }
                        } label: {
                            Text("记录汇率")
                        }
                        .buttonStyle(GhostButtonStyle())
                        .disabled(rateFrom == rateTo || Decimal(string: rateText) == nil)
                    }

                    if !state.dashboard.missingRates.isEmpty {
                        HStack(spacing: 8) {
                            Text("本月缺少到 \(base) 的汇率：")
                                .font(.system(size: 11))
                                .foregroundStyle(Palette.orange)
                            ForEach(state.dashboard.missingRates, id: \.self) { code in
                                Button(CurrencyCatalog.displayName(for: code, locale: state.displayLocale)) {
                                    rateFrom = code
                                    rateTo = base
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Palette.orange)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(Palette.orange.opacity(0.12)))
                            }
                        }
                    }

                    if state.exchangeRates.isEmpty {
                        Text("还没有汇率记录。添加后，外币流水会自动折算为 \(CurrencyCatalog.displayName(for: base, locale: state.displayLocale))。")
                            .font(.system(size: 11))
                            .foregroundStyle(Palette.tertiaryText)
                    } else {
                        ScrollView {
                            VStack(spacing: 0) {
                                ForEach(state.exchangeRates) { rate in
                                    HStack(spacing: 8) {
                                        Text("1 \(rate.fromCurrency) = \(Format.plain(rate.rate)) \(rate.toCurrency)")
                                            .font(.system(size: 12, weight: .semibold))
                                            .monospacedDigit()
                                        if rate.toCurrency == base {
                                            Text("基准")
                                                .font(.system(size: 9, weight: .bold))
                                                .foregroundStyle(Palette.mint)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(Capsule().fill(Palette.mint.opacity(0.12)))
                                        }
                                        Spacer()
                                        Text(Format.day(rate.effectiveAt))
                                            .font(.system(size: 10))
                                            .foregroundStyle(Palette.tertiaryText)
                                        Button {
                                            Task { await state.perform { try await state.deleteExchangeRate(rate) } }
                                        } label: {
                                            Image(systemName: "trash")
                                                .font(.system(size: 10))
                                                .foregroundStyle(Palette.secondaryText)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(.vertical, 7)
                                    if rate.id != state.exchangeRates.last?.id {
                                        Divider().overlay(Color.white.opacity(0.05))
                                    }
                                }
                            }
                        }
                        .frame(maxHeight: 240)
                    }
                }
            }

            Panel {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("AI 记账")
                            .font(.system(size: 15, weight: .bold))
                        Spacer()
                        Text(LocalizedStringKey(state.aiConfigured ? "已配置" : "未配置"))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(state.aiConfigured ? Palette.mint : Palette.tertiaryText)
                    }
                    Text("连接任意 OpenAI 兼容端点（/chat/completions）。账单会先在本地提取文字和图片，再发送到你填写的服务；API Key 只保存在本机数据目录（权限 0600）。")
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            FieldLabel("Base URL")
                            TextField("https://your-gateway/v1", text: $aiBaseURL)
                                .textFieldStyle(.plain)
                                .fieldBackground()
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            FieldLabel("模型")
                            TextField("模型名称", text: $aiModel)
                                .textFieldStyle(.plain)
                                .fieldBackground()
                                .frame(width: 200)
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        FieldLabel("API Key")
                        SecureField("sk-…", text: $aiAPIKey)
                            .textFieldStyle(.plain)
                            .fieldBackground()
                    }

                    Toggle("发送原始图片与 PDF 页面（关闭后只发送本地提取的文字）", isOn: $aiSendImages)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.secondaryText)

                    if AIConfiguration(
                        baseURL: aiBaseURL,
                        model: aiModel,
                        apiKey: aiAPIKey
                    ).usesInsecureRemoteHTTP {
                        Text("当前 Base URL 使用远程 HTTP，API Key 和账单内容会以明文传输；建议改用 HTTPS。")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Palette.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    HStack(spacing: 10) {
                        Button {
                            Task { await saveAI() }
                        } label: {
                            if aiSaving {
                                ProgressView().controlSize(.small)
                            } else {
                                Text("保存 AI 配置")
                            }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(aiSaving || aiTesting)

                        Button {
                            Task { await testAI() }
                        } label: {
                            if aiTesting {
                                ProgressView().controlSize(.small)
                            } else {
                                Label("测试连接", systemImage: "bolt.horizontal")
                            }
                        }
                        .buttonStyle(GhostButtonStyle())
                        .disabled(aiSaving || aiTesting || aiBaseURL.isEmpty || aiModel.isEmpty || aiAPIKey.isEmpty)

                        Spacer()

                        if let aiStatus {
                            Text(aiStatus)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Palette.mint)
                                .lineLimit(2)
                        }
                        if let aiError {
                            Text(aiError)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Palette.danger)
                                .lineLimit(2)
                        }
                    }
                }
            }

            Panel {
                VStack(alignment: .leading, spacing: 14) {
                    Text("数据与备份")
                        .font(.system(size: 15, weight: .bold))
                    Text("CSV 使用稳定的导出格式；备份是完整的 SQL 快照。启动时距上次备份超过 24 小时会自动备份，保留最近 7 份。")
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.secondaryText)

                    HStack(spacing: 10) {
                        Button {
                            Task { await prepareExport() }
                        } label: {
                            Label("导出 CSV", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(GhostButtonStyle())

                        Button {
                            importingCSV = true
                        } label: {
                            Label("导入 CSV", systemImage: "square.and.arrow.down")
                        }
                        .buttonStyle(GhostButtonStyle())

                        Divider().frame(height: 20)

                        Button {
                            Task { await makeBackup() }
                        } label: {
                            Label("立即备份", systemImage: "archivebox")
                        }
                        .buttonStyle(GhostButtonStyle())

                        Button {
                            importingBackup = true
                        } label: {
                            Label("恢复备份", systemImage: "clock.arrow.circlepath")
                        }
                        .buttonStyle(GhostButtonStyle())

                        Spacer()

                        Button("打开备份目录") {
                            if let directory = state.backupsDirectory() {
                                NSWorkspace.shared.open(directory)
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Palette.mint)
                    }

                    if let statusMessage {
                        Text(statusMessage)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Palette.mint)
                    }
                    if let errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Palette.danger)
                    }
                }
            }

            Panel {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        Text("关于 OpenBill")
                            .font(.system(size: 15, weight: .bold))
                        Spacer()
                        Text("版本 \(AppState.appVersion) · 单用户本地账本")
                            .font(.system(size: 11))
                            .foregroundStyle(Palette.secondaryText)
                        Button {
                            Task { await state.checkForUpdates(manual: true) }
                        } label: {
                            if state.checkingForUpdates {
                                ProgressView().controlSize(.small)
                            } else {
                                Text("检查更新…")
                            }
                        }
                        .buttonStyle(GhostButtonStyle())
                        .disabled(state.checkingForUpdates)
                    }
                    Toggle("检查更新", isOn: $checkForUpdatesEnabled)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Palette.secondaryText)
                    Text("开启后会在启动后自动检查 GitHub Releases 上的新版本，最多每 24 小时一次；关闭后不会发起任何网络请求。")
                        .font(.system(size: 10))
                        .foregroundStyle(Palette.tertiaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    if let root = state.paths?.root {
                        HStack(spacing: 8) {
                            Text(root.path)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(Palette.tertiaryText)
                                .textSelection(.enabled)
                            Button("显示") {
                                NSWorkspace.shared.open(root)
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Palette.mint)
                        }
                    }
                }
            }
        }
        .onAppear(perform: syncFromState)
        .fileExporter(
            isPresented: $exportingCSV,
            document: csvDocument,
            contentType: .commaSeparatedText,
            defaultFilename: "openbill.csv"
        ) { result in
            switch result {
            case .success(let url):
                statusMessage = state.localized("已导出到 %@", url.lastPathComponent)
            case .failure(let error):
                errorMessage = error.localizedDescription
            }
        }
        .fileImporter(
            isPresented: $importingCSV,
            allowedContentTypes: [.commaSeparatedText, .plainText],
            allowsMultipleSelection: false
        ) { result in
            Task { await importCSV(result) }
        }
        .fileImporter(
            isPresented: $importingBackup,
            allowedContentTypes: [UTType(filenameExtension: "sql") ?? .plainText],
            allowsMultipleSelection: false
        ) { result in
            Task { await restoreBackup(result) }
        }
    }

    private func syncFromState() {
        baseCurrency = state.baseCurrency
        rateTo = state.baseCurrency
        locale = state.settings.locale
        aiBaseURL = state.aiBaseURL
        aiModel = state.aiModel
        aiAPIKey = state.aiAPIKey
        aiSendImages = state.aiSendImages
    }

    private func saveAI() async {
        aiSaving = true
        aiStatus = nil
        aiError = nil
        defer { aiSaving = false }
        do {
            try state.saveAIConfiguration(
                baseURL: aiBaseURL,
                model: aiModel,
                apiKey: aiAPIKey,
                sendImages: aiSendImages
            )
            aiBaseURL = state.aiBaseURL
            aiModel = state.aiModel
            aiAPIKey = state.aiAPIKey
            aiSendImages = state.aiSendImages
            aiStatus = state.localized("AI 配置已保存")
        } catch {
            aiError = error.localizedDescription
        }
    }

    private func testAI() async {
        aiTesting = true
        aiStatus = nil
        aiError = nil
        defer { aiTesting = false }
        let configuration = AIConfiguration(
            baseURL: aiBaseURL,
            model: aiModel,
            apiKey: aiAPIKey,
            sendImages: aiSendImages
        )
        do {
            let reply = try await OpenAICompatibleClient(configuration: configuration).testConnection()
            aiStatus = state.localized("连接成功：%@", reply)
        } catch {
            aiError = error.localizedDescription
        }
    }

    private func saveSettings() async {
        savingSettings = true
        errorMessage = nil
        defer { savingSettings = false }
        let previousBase = state.baseCurrency
        do {
            try await state.saveSettings(
                baseCurrency: CurrencyCatalog.normalize(baseCurrency),
                locale: locale
            )
            baseCurrency = state.baseCurrency
            if state.baseCurrency != previousBase {
                rateTo = state.baseCurrency
                statusMessage = state.localized("设置已保存；基准币种已变更，请确认汇率")
            } else {
                statusMessage = state.localized("设置已保存")
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func addRate() async {
        guard rateFrom != rateTo, let value = Decimal(string: rateText), value > 0 else { return }
        errorMessage = nil
        do {
            try await state.createExchangeRate(from: rateFrom, to: base, rate: value)
            rateText = ""
            statusMessage = state.localized("汇率已记录")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func prepareExport() async {
        errorMessage = nil
        do {
            let data = try await state.exportCSVData()
            csvDocument = DataDocument(data: data)
            exportingCSV = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func importCSV(_ result: Result<[URL], Error>) async {
        do {
            guard let url = try result.get().first else { return }
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            let report = try await state.importCSV(data: data)
            var message = state.localized("已导入 %lld 条流水", report.transactions.count)
            if !report.skipped.isEmpty {
                message += state.localized("，跳过 %lld 行", report.skipped.count)
            }
            if let first = report.skipped.first {
                message += state.localized("（第 %lld 行：%@）", first.line, first.reason)
            }
            statusMessage = message
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func makeBackup() async {
        errorMessage = nil
        do {
            let url = try await state.backupURL()
            statusMessage = state.localized("备份已保存：%@", url.lastPathComponent)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func restoreBackup(_ result: Result<[URL], Error>) async {
        do {
            guard let url = try result.get().first else { return }
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            try await state.restoreBackup(from: url)
            statusMessage = state.localized("已从 %@ 恢复", url.lastPathComponent)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Small FileDocument wrapper for exporting generated CSV data.
struct DataDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText, .plainText] }

    var data: Data

    init(data: Data = Data()) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
