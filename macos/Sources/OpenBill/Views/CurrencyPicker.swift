import OpenBillCore
import SwiftUI

/// 可搜索的货币选择器。外观与普通输入框一致，点击后弹出带搜索的列表。
struct CurrencyPicker: View {
    @Binding var code: String
    var placeholder = "币种"

    @Environment(\.locale) private var locale
    @ViewState private var isPresented = false
    @ViewState private var query = ""

    private var selection: CurrencyInfo {
        CurrencyCatalog.info(for: code)
    }

    private func name(for code: String) -> String {
        CurrencyCatalog.name(for: code, locale: locale)
    }

    private var filtered: [CurrencyInfo] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return CurrencyCatalog.all }
        return CurrencyCatalog.all.filter { item in
            item.code.lowercased().contains(needle)
                || name(for: item.code).lowercased().contains(needle)
                || item.symbol.lowercased().contains(needle)
        }
    }

    var body: some View {
        Button {
            query = ""
            isPresented = true
        } label: {
            HStack(spacing: 6) {
                if code.isEmpty {
                    Text(LocalizedStringKey(placeholder))
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.tertiaryText)
                } else {
                    Text(selection.code)
                        .font(.system(size: 12, weight: .semibold))
                    Text(name(for: selection.code))
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.secondaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Palette.tertiaryText)
            }
            .fieldBackground()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Palette.secondaryText)
                    TextField("搜索代码或名称，如 EUR / 欧元", text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)

                Divider().overlay(Color.white.opacity(0.08))

                if filtered.isEmpty {
                    VStack(spacing: 8) {
                        Text("没有匹配的货币")
                            .font(.system(size: 12))
                            .foregroundStyle(Palette.secondaryText)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(filtered) { item in
                                Button {
                                    code = item.code
                                    isPresented = false
                                } label: {
                                    HStack(spacing: 8) {
                                        Text(item.code)
                                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                                            .foregroundStyle(Palette.mint)
                                            .frame(width: 38, alignment: .leading)
                                        Text(name(for: item.code))
                                            .font(.system(size: 12))
                                            .lineLimit(1)
                                        Spacer()
                                        Text(item.symbol)
                                            .font(.system(size: 11))
                                            .foregroundStyle(Palette.tertiaryText)
                                        if item.code == CurrencyCatalog.normalize(code) {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 10, weight: .bold))
                                                .foregroundStyle(Palette.mint)
                                        }
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                if item.id != filtered.last?.id {
                                    Divider().overlay(Color.white.opacity(0.04))
                                }
                            }
                        }
                    }
                }
            }
            .frame(width: 300, height: 350)
            .background(Palette.inkElevated)
        }
    }
}
