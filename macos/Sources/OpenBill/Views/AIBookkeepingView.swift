import SwiftUI
import UniformTypeIdentifiers
import OpenBillCore

struct AIBookkeepingView: View {
    @Environment(AppState.self) private var state
    @ViewState private var importing = false
    @ViewState private var dropTargeted = false
    @ViewState private var editingProposal: AIProposedTransaction?

    private var allowedTypes: [UTType] {
        var types: [UTType] = [.commaSeparatedText, .plainText, .pdf, .image]
        if let xlsx = UTType(filenameExtension: "xlsx") {
            types.append(xlsx)
        }
        return types
    }

    var body: some View {
        @Bindable var session = state.aiSession

        VStack(alignment: .leading, spacing: 16) {
            if !state.aiConfigured {
                configurationCard
            }

            dropZone
                .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
                    loadProviders(providers)
                    return true
                }

            if !session.files.isEmpty {
                fileList(session)
            }

            if session.isBusy, let progress = session.progressText {
                progressCard(progress, session: session)
            }

            if let error = session.errorMessage {
                messageCard(error, color: Palette.danger, symbol: "exclamationmark.triangle.fill")
            }

            if let completion = session.completionMessage {
                messageCard(completion, color: Palette.mint, symbol: "checkmark.circle.fill")
            }

            if !session.questions.isEmpty {
                questionSection(session)
            }

            if !session.warnings.isEmpty {
                warningsCard(session.warnings, mode: session.mode)
            }

            if !session.proposals.isEmpty, session.questions.isEmpty {
                proposalSection(session)
            }

            if session.proposals.isEmpty, !session.summary.isEmpty, !session.isBusy {
                Panel {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("AI 说明")
                            .font(.system(size: 15, weight: .bold))
                        Text(session.summary)
                            .font(.system(size: 12))
                            .foregroundStyle(Palette.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .fileImporter(
            isPresented: $importing,
            allowedContentTypes: allowedTypes,
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                state.addAIFiles(urls)
            }
        }
        .sheet(item: $editingProposal) { proposal in
            AIProposalEditor(
                proposal: proposal,
                accounts: state.accounts,
                categories: state.categories
            ) { updated in
                if let index = state.aiSession.proposals.firstIndex(where: { $0.id == updated.id }) {
                    state.aiSession.proposals[index] = updated
                }
            }
            .environment(state)
        }
    }

    // MARK: - Cards

    private var configurationCard: some View {
        Panel {
            HStack(spacing: 16) {
                Image(systemName: "sparkles")
                    .font(.system(size: 24))
                    .foregroundStyle(Palette.mint)
                VStack(alignment: .leading, spacing: 4) {
                    Text("先配置 AI 端点")
                        .font(.system(size: 15, weight: .bold))
                    Text("填写 OpenAI 兼容的 Base URL、模型名和 API Key 后即可开始。账单内容只会发送到你配置的端点。")
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button {
                    state.page = .settings
                } label: {
                    Label("去设置", systemImage: "gearshape")
                }
                .buttonStyle(GhostButtonStyle())
            }
        }
    }

    private var dropZone: some View {
        Button {
            importing = true
        } label: {
            VStack(spacing: 10) {
                Image(systemName: dropTargeted ? "arrow.down.circle.fill" : "tray.and.arrow.down")
                    .font(.system(size: 30, weight: .light))
                    .foregroundStyle(dropTargeted ? Palette.mint : Palette.cyan)
                Text(LocalizedStringKey(dropTargeted ? "松手即可加入账单" : "把账单文件拖到这里"))
                    .font(.system(size: 15, weight: .bold))
                Text("支持 CSV / TXT、PDF、图片截图、Excel .xlsx；也可以点击选择文件")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.secondaryText)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 34)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color.white.opacity(dropTargeted ? 0.07 : 0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(
                        dropTargeted ? Palette.mint.opacity(0.7) : Color.white.opacity(0.14),
                        style: StrokeStyle(lineWidth: 1.5, dash: [7, 5])
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(state.aiSession.isBusy)
    }

    private func fileList(_ session: AIImportSession) -> some View {
        Panel {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("已选择 \(String(session.files.count)) 个文件")
                        .font(.system(size: 15, weight: .bold))
                    Spacer()
                    Button("清空") {
                        state.resetAISession()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Palette.secondaryText)

                    Button {
                        state.analyzeAIFiles()
                    } label: {
                        if session.isBusy {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("开始分析", systemImage: "sparkles")
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!session.canAnalyze || !state.aiConfigured)
                }

                ForEach(session.files) { file in
                    HStack(spacing: 10) {
                        Image(systemName: file.kind.symbol)
                            .font(.system(size: 15))
                            .foregroundStyle(Palette.cyan)
                            .frame(width: 22)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(file.displayName)
                                .font(.system(size: 12, weight: .semibold))
                                .lineLimit(1)
                            Text("\(file.kind.label) · \(file.sizeText)")
                                .font(.system(size: 10))
                                .foregroundStyle(Palette.tertiaryText)
                        }
                        Spacer()
                        Button {
                            state.aiSession.removeFile(file)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Palette.secondaryText)
                        }
                        .buttonStyle(.plain)
                        .disabled(session.isBusy)
                    }
                    .padding(.vertical, 5)
                    if file.id != session.files.last?.id {
                        Divider().overlay(Color.white.opacity(0.05))
                    }
                }
            }
        }
    }

    private func progressCard(_ text: String, session: AIImportSession) -> some View {
        Panel {
            HStack(spacing: 14) {
                ProgressView().controlSize(.small)
                Text(text)
                    .font(.system(size: 12, weight: .medium))
                Spacer()
                Button("取消") {
                    session.cancel()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.secondaryText)
            }
        }
    }

    private func messageCard(_ text: String, color: Color, symbol: String) -> some View {
        Panel {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 16))
                    .foregroundStyle(color)
                Text(text)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(color)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func questionSection(_ session: AIImportSession) -> some View {
        Panel {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("AI 需要确认")
                        .font(.system(size: 15, weight: .bold))
                    Spacer()
                    Text("\(String(session.questions.count)) 个问题")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Palette.tertiaryText)
                }
                Text("回答后 AI 会继续整理；也可以留空，让它在结果里标注不确定项。")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.secondaryText)

                ForEach(session.questions) { question in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(question.prompt)
                            .font(.system(size: 12, weight: .semibold))
                        if !question.options.isEmpty {
                            HStack(spacing: 8) {
                                ForEach(question.options, id: \.self) { option in
                                    Button {
                                        session.answers[question.id] = option
                                    } label: {
                                        Text(option)
                                            .font(.system(size: 11, weight: .semibold))
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(
                                                Capsule().fill(
                                                    session.answers[question.id] == option
                                                        ? Palette.mint
                                                        : Color.white.opacity(0.06)
                                                )
                                            )
                                            .foregroundStyle(
                                                session.answers[question.id] == option
                                                    ? Palette.ink
                                                    : Color.white.opacity(0.8)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        if question.allowCustom || question.options.isEmpty {
                            TextField("输入回答", text: answerBinding(question))
                                .textFieldStyle(.plain)
                                .fieldBackground()
                        }
                    }
                    .padding(.vertical, 4)
                }

                HStack {
                    Spacer()
                    Button {
                        state.submitAIAnswers()
                    } label: {
                        Label("提交回答并继续", systemImage: "arrow.right.circle")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(session.isBusy)
                }
            }
        }
    }

    private func answerBinding(_ question: AIQuestion) -> Binding<String> {
        Binding(
            get: { state.aiSession.answers[question.id] ?? "" },
            set: { state.aiSession.answers[question.id] = $0 }
        )
    }

    private func warningsCard(_ warnings: [String], mode: AIAnalysisMode) -> some View {
        Panel {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("处理提示")
                        .font(.system(size: 13, weight: .bold))
                    Spacer()
                    Text(LocalizedStringKey(mode == .tools ? "工具模式" : "JSON 模式"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Palette.tertiaryText)
                }
                ForEach(Array(warnings.enumerated()), id: \.offset) { _, warning in
                    Text("· \(warning)")
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func proposalSection(_ session: AIImportSession) -> some View {
        @Bindable var session = session

        return Panel {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("待入账流水")
                            .font(.system(size: 15, weight: .bold))
                        Text("已选择 \(String(session.selectedCount)) / \(String(session.proposals.count)) 条；有红色问题的行需要先补全。")
                            .font(.system(size: 11))
                            .foregroundStyle(Palette.secondaryText)
                    }
                    Spacer()
                    Button {
                        Task { await state.importAIProposals() }
                    } label: {
                        if session.phase == .importing {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("导入选中", systemImage: "square.and.arrow.down")
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(session.selectedCount == 0 || session.phase == .importing)
                }

                LazyVStack(spacing: 0) {
                    ForEach($session.proposals) { $proposal in
                        AIProposalRow(
                            proposal: $proposal,
                            accounts: state.accounts,
                            categories: state.categories,
                            onEdit: { editingProposal = proposal }
                        )
                    }
                }
            }
        }
    }

    // MARK: - Drag and drop

    private func loadProviders(_ providers: [NSItemProvider]) {
        let group = DispatchGroup()
        var urls: [URL] = []
        let lock = NSLock()

        for provider in providers {
            guard provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) else { continue }
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                defer { group.leave() }
                let url: URL?
                if let direct = item as? URL {
                    url = direct
                } else if let data = item as? Data {
                    url = URL(dataRepresentation: data, relativeTo: nil)
                } else {
                    url = nil
                }
                guard let url, !url.hasDirectoryPath else { return }
                lock.lock()
                urls.append(url)
                lock.unlock()
            }
        }

        group.notify(queue: .main) {
            if urls.isEmpty { return }
            state.addAIFiles(urls)
        }
    }
}

// MARK: - Proposal row

private struct AIProposalRow: View {
    @Binding var proposal: AIProposedTransaction
    let accounts: [Account]
    let categories: [LedgerCategory]
    let onEdit: () -> Void

    private var availableCategories: [LedgerCategory] {
        categories.filter { $0.kind == (proposal.kind == .income ? .income : .expense) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Toggle("", isOn: $proposal.isIncluded)
                    .toggleStyle(.checkbox)
                    .labelsHidden()

                KindBadge(kind: proposal.kind)

                Text(Format.day(proposal.occurredAt))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.secondaryText)

                Spacer()

                Text(proposal.amountText.isEmpty ? "—" : "\(proposal.amountText) \(proposal.currency)")
                    .font(.system(size: 13, weight: .bold))
                    .monospacedDigit()

                Button(action: onEdit) {
                    Image(systemName: "pencil")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Palette.secondaryText)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                Picker("", selection: $proposal.accountID) {
                    if proposal.accountID.isEmpty {
                        Text("选择账户").tag("")
                    }
                    ForEach(accounts.filter { !$0.archived }) { account in
                        Text("\(account.name) (\(account.currency))").tag(account.id)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 190)
                .onChange(of: proposal.accountID) { _, id in
                    proposal.accountName = accounts.first { $0.id == id }?.name ?? proposal.accountName
                }

                if proposal.kind != .transfer {
                    Picker("", selection: categoryBinding) {
                        Text("未分类").tag("")
                        ForEach(availableCategories) { category in
                            Text(LocalizedStringKey(category.name)).tag(category.id)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 150)
                    .onChange(of: proposal.categoryID) { _, id in
                        if let id,
                           let category = categories.first(where: { $0.id == id }) {
                            proposal.categoryName = category.name
                        }
                    }
                } else {
                    Text(AppLocalization.format("转入：%@", proposal.destinationAccountName.isEmpty ? AppLocalization.string("未选择") : proposal.destinationAccountName))
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.secondaryText)
                }

                Text(LocalizedStringKey(proposal.note.isEmpty ? "无备注" : proposal.note))
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer()

                if !proposal.sourceFile.isEmpty {
                    Text(proposal.sourceFile)
                        .font(.system(size: 9))
                        .foregroundStyle(Palette.tertiaryText)
                        .lineLimit(1)
                }
            }

            if !proposal.blockingIssues.isEmpty {
                Text(proposal.blockingIssues.joined(separator: "；"))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Palette.danger)
            } else if let first = proposal.warnings.first {
                Text("⚠ \(first)")
                    .font(.system(size: 10))
                    .foregroundStyle(Palette.orange)
            }
        }
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) {
            Divider().overlay(Color.white.opacity(0.05))
        }
    }

    private var categoryBinding: Binding<String> {
        Binding(
            get: { proposal.categoryID ?? "" },
            set: { proposal.categoryID = $0.isEmpty ? nil : $0 }
        )
    }
}

// MARK: - Editor

struct AIProposalEditor: View {
    @Environment(\.dismiss) private var dismiss
    let proposal: AIProposedTransaction
    let accounts: [Account]
    let categories: [LedgerCategory]
    let onSave: (AIProposedTransaction) -> Void

    @ViewState private var kind: TransactionKind = .expense
    @ViewState private var occurredAt = Date()
    @ViewState private var amountText = ""
    @ViewState private var currency = "CNY"
    @ViewState private var accountID = ""
    @ViewState private var categoryID = ""
    @ViewState private var destinationAccountID = ""
    @ViewState private var destinationAmountText = ""
    @ViewState private var feeText = "0"
    @ViewState private var note = ""
    @ViewState private var warnings: [String] = []

    init(
        proposal: AIProposedTransaction,
        accounts: [Account],
        categories: [LedgerCategory],
        onSave: @escaping (AIProposedTransaction) -> Void
    ) {
        self.proposal = proposal
        self.accounts = accounts
        self.categories = categories
        self.onSave = onSave
        _kind = ViewState(initialValue: proposal.kind)
        _occurredAt = ViewState(initialValue: proposal.occurredAt)
        _amountText = ViewState(initialValue: proposal.amountText)
        _currency = ViewState(initialValue: proposal.currency)
        _accountID = ViewState(initialValue: proposal.accountID)
        _categoryID = ViewState(initialValue: proposal.categoryID ?? "")
        _destinationAccountID = ViewState(initialValue: proposal.destinationAccountID ?? "")
        _destinationAmountText = ViewState(initialValue: proposal.destinationAmountText)
        _feeText = ViewState(initialValue: proposal.feeText)
        _note = ViewState(initialValue: proposal.note)
        _warnings = ViewState(initialValue: proposal.warnings)
    }

    private var availableCategories: [LedgerCategory] {
        categories.filter { $0.kind == (kind == .income ? .income : .expense) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("编辑流水")
                    .font(.system(size: 20, weight: .black))
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Color.white.opacity(0.06)))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Palette.secondaryText)
            }
            .padding(.horizontal, 24)
            .padding(.top, 22)
            .padding(.bottom, 16)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Picker("", selection: $kind) {
                        Text("支出").tag(TransactionKind.expense)
                        Text("收入").tag(TransactionKind.income)
                        Text("转账").tag(TransactionKind.transfer)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 14) {
                        GridRow {
                            field("日期") {
                                DatePicker("", selection: $occurredAt, displayedComponents: [.date])
                                    .labelsHidden()
                            }
                            field("金额") {
                                TextField("0.00", text: $amountText)
                                    .textFieldStyle(.plain)
                                    .fieldBackground()
                            }
                            field("币种") {
                                CurrencyPicker(code: $currency)
                            }
                        }
                        GridRow {
                            field("账户") {
                                Picker("", selection: $accountID) {
                                    Text("选择账户").tag("")
                                    ForEach(accounts.filter { !$0.archived }) { account in
                                        Text("\(account.name) (\(account.currency))").tag(account.id)
                                    }
                                }
                                .labelsHidden()
                            }
                            if kind == .transfer {
                                field("转入账户") {
                                    Picker("", selection: $destinationAccountID) {
                                        Text("选择账户").tag("")
                                        ForEach(accounts.filter { !$0.archived && $0.id != accountID }) { account in
                                            Text("\(account.name) (\(account.currency))").tag(account.id)
                                        }
                                    }
                                    .labelsHidden()
                                }
                            } else {
                                field("分类") {
                                    Picker("", selection: $categoryID) {
                                        Text("未分类").tag("")
                                        ForEach(availableCategories) { category in
                                            Text(LocalizedStringKey(category.name)).tag(category.id)
                                        }
                                    }
                                    .labelsHidden()
                                }
                            }
                        }
                        if kind == .transfer {
                            GridRow {
                                field("实际到账") {
                                    TextField("0.00", text: $destinationAmountText)
                                        .textFieldStyle(.plain)
                                        .fieldBackground()
                                }
                                field("手续费/损耗") {
                                    TextField("0", text: $feeText)
                                        .textFieldStyle(.plain)
                                        .fieldBackground()
                                }
                            }
                        }
                        GridRow {
                            field("备注") {
                                TextField("备注", text: $note)
                                    .textFieldStyle(.plain)
                                    .fieldBackground()
                            }
                        }
                    }

                    if !warnings.isEmpty {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("AI 提示")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Palette.orange)
                            ForEach(Array(warnings.enumerated()), id: \.offset) { _, warning in
                                Text("· \(warning)")
                                    .font(.system(size: 10))
                                    .foregroundStyle(Palette.secondaryText)
                            }
                        }
                    }

                    HStack {
                        Spacer()
                        Button("取消") { dismiss() }
                            .buttonStyle(GhostButtonStyle())
                        Button("保存") { save() }
                            .buttonStyle(PrimaryButtonStyle())
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
        }
        .frame(width: 620, height: 480)
        .background(AppBackground())
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            FieldLabel(label)
            content()
        }
    }

    private func save() {
        var updated = proposal
        updated.kind = kind
        updated.occurredAt = occurredAt
        updated.amountText = amountText
        updated.currency = currency
        updated.accountID = accountID
        updated.accountName = accounts.first { $0.id == accountID }?.name ?? updated.accountName
        updated.categoryID = kind == .transfer ? nil : (categoryID.isEmpty ? nil : categoryID)
        updated.categoryName = kind == .transfer
            ? ""
            : (categories.first { $0.id == categoryID }?.name ?? updated.categoryName)
        updated.destinationAccountID = kind == .transfer ? (destinationAccountID.isEmpty ? nil : destinationAccountID) : nil
        updated.destinationAccountName = accounts.first { $0.id == destinationAccountID }?.name ?? updated.destinationAccountName
        updated.destinationAmountText = destinationAmountText
        updated.feeText = feeText
        updated.note = note
        updated.warnings = warnings
        onSave(updated)
        dismiss()
    }
}
