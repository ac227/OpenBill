import SwiftUI
import OpenBillCore

struct MainView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        @Bindable var state = state
        HStack(spacing: 0) {
            SidebarView()
                .frame(width: 224)
            Divider().overlay(Color.white.opacity(0.08))
            PageContainer()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(AppBackground())
        .sheet(isPresented: $state.showEntry) {
            EntrySheet()
                .environment(state)
        }
        .sheet(item: $state.selectedTransaction) { transaction in
            TransactionDetailView(transaction: transaction)
                .environment(state)
        }
        .sheet(item: $state.updateInfo) { info in
            UpdateSheet(info: info)
                .environment(state)
        }
        .alert("检查更新", isPresented: Binding(
            get: { state.upToDateMessage != nil },
            set: { if !$0 { state.upToDateMessage = nil } }
        )) {
            Button("好", role: .cancel) { state.upToDateMessage = nil }
        } message: {
            Text(state.upToDateMessage ?? "")
        }
        .overlay(alignment: .top) {
            if let error = state.bannerError {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.circle.fill")
                    Text(error).lineLimit(2)
                    Spacer()
                    Button {
                        state.bannerError = nil
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.plain)
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color(red: 1, green: 0.82, blue: 0.6))
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(red: 0.35, green: 0.2, blue: 0.05).opacity(0.92))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Palette.orange.opacity(0.35), lineWidth: 1)
                )
                .padding(.top, 30)
                .padding(.horizontal, 24)
                .frame(maxWidth: 720)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
    }
}

private struct SidebarView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Palette.mint)
                        .frame(width: 32, height: 32)
                    Image(systemName: "dollarsign.circle.fill")
                        .font(.system(size: 19))
                        .foregroundStyle(Palette.ink)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("OpenBill")
                        .font(.system(size: 19, weight: .black))
                    Text("PRIVATE LEDGER")
                        .font(.system(size: 8, weight: .semibold))
                        .tracking(2.4)
                        .foregroundStyle(Palette.tertiaryText)
                }
            }
            .padding(.top, 34)
            .padding(.horizontal, 20)

            VStack(spacing: 3) {
                ForEach(AppState.Page.allCases) { page in
                    Button {
                        state.page = page
                    } label: {
                        HStack(spacing: 11) {
                            Image(systemName: page.symbol)
                                .font(.system(size: 14, weight: .medium))
                                .frame(width: 18)
                            Text(LocalizedStringKey(page.title))
                                .font(.system(size: 13, weight: state.page == page ? .bold : .medium))
                            Spacer()
                            if state.page == page {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10, weight: .bold))
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(state.page == page ? Palette.mint : .clear)
                        )
                        .foregroundStyle(state.page == page ? Palette.ink : Color.white.opacity(0.58))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 30)
            .padding(.horizontal, 12)

            Spacer(minLength: 20)

            VStack(alignment: .leading, spacing: 8) {
                Text("基准币种")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(1.2)
                    .foregroundStyle(Palette.secondaryText)
                Text(state.baseCurrency)
                    .font(.system(size: 20, weight: .black))
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.08))
                        Capsule()
                            .fill(Palette.cyan)
                            .frame(width: proxy.size.width * 0.66)
                    }
                }
                .frame(height: 4)
                .padding(.top, 2)
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.09), lineWidth: 1)
            )
            .padding(.horizontal, 14)
            .padding(.bottom, 16)
        }
        .background(Color.white.opacity(0.018))
    }
}

private struct PageContainer: View {
    @Environment(AppState.self) private var state

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Date.now.formatted(.dateTime.locale(state.displayLocale).year().month(.wide)))
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(1.6)
                        .foregroundStyle(Palette.mint)
                    Text(LocalizedStringKey(state.page?.title ?? "总览"))
                        .font(.system(size: 20, weight: .bold))
                }
                Spacer()
                if state.page == .overview || state.page == .budgets {
                    MonthStepper()
                }
                Button {
                    state.showEntry = true
                } label: {
                    Label("记一笔", systemImage: "plus")
                }
                .buttonStyle(PrimaryButtonStyle())
                .keyboardShortcut("n", modifiers: .command)
            }
            .padding(.horizontal, 26)
            .padding(.top, 30)
            .padding(.bottom, 16)

            ScrollView {
                Group {
                    switch state.page ?? .overview {
                    case .overview:
                        DashboardView()
                    case .ai:
                        AIBookkeepingView()
                    case .transactions:
                        TransactionsView()
                    case .accounts:
                        AccountsView()
                    case .budgets:
                        BudgetsView()
                    case .debts:
                        DebtsView()
                    case .recurring:
                        RecurringView()
                    case .categories:
                        CategoriesView()
                    case .settings:
                        SettingsView()
                    }
                }
                .padding(.horizontal, 26)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.automatic)
        }
    }
}

private struct MonthStepper: View {
    @Environment(AppState.self) private var state

    var body: some View {
        HStack(spacing: 2) {
            Button {
                shift(-1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Palette.secondaryText)

            Text(Format.monthTitle(state.month))
                .font(.system(size: 12, weight: .semibold))
                .frame(minWidth: 88)

            Button {
                shift(1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Palette.secondaryText)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(
            Capsule().fill(Color.white.opacity(0.05))
        )
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
    }

    private func shift(_ delta: Int) {
        let parts = state.month.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2 else { return }
        var components = DateComponents()
        components.year = parts[0]
        components.month = parts[1] + delta
        components.day = 1
        let calendar = Calendar(identifier: .gregorian)
        guard let date = calendar.date(from: components) else { return }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM"
        Task { await state.setMonth(formatter.string(from: date)) }
    }
}
