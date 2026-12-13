import SwiftUI
import OpenBillCore

struct CategoriesView: View {
    @Environment(AppState.self) private var state
    @ViewState private var showingNew = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .bottom) {
                SectionHeader(title: "收支分类", subtitle: "系统分类保留，自定义分类可按需维护")
                Spacer()
                Button {
                    showingNew = true
                } label: {
                    Label("新增分类", systemImage: "plus")
                }
                .buttonStyle(GhostButtonStyle())
            }

            HStack(alignment: .top, spacing: 16) {
                categoryPanel(kind: .expense, title: "支出分类")
                categoryPanel(kind: .income, title: "收入分类")
            }
        }
        .sheet(isPresented: $showingNew) {
            NewCategorySheet()
                .environment(state)
        }
    }

    private func categoryPanel(kind: CategoryKind, title: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(LocalizedStringKey(title))
                    .font(.system(size: 15, weight: .bold))
                Spacer()
                Text("\(state.categories.filter { $0.kind == kind }.count)")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.secondaryText)
            }
            FlowLayout(spacing: 8) {
                ForEach(state.categories.filter { $0.kind == kind }) { category in
                    HStack(spacing: 5) {
                        Text(LocalizedStringKey(category.name))
                            .font(.system(size: 12, weight: .medium))
                        if category.builtIn {
                            Text("内置")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(Palette.mint)
                        } else {
                            Button {
                                Task { await state.perform { try await state.deleteCategory(category) } }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(Palette.secondaryText)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        Capsule().fill(Color.white.opacity(0.05))
                    )
                    .overlay(
                        Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel(padding: 18)
    }
}

private struct NewCategorySheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss

    @ViewState private var name = ""
    @ViewState private var kind: CategoryKind = .expense
    @ViewState private var saving = false
    @ViewState private var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            Text("新增分类")
                .font(.system(size: 19, weight: .black))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.top, 22)
                .padding(.bottom, 16)

            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    FieldLabel("分类名称")
                    TextField("例如：咖啡", text: $name)
                        .textFieldStyle(.plain)
                        .fieldBackground()
                }
                VStack(alignment: .leading, spacing: 6) {
                    FieldLabel("类型")
                    Picker("", selection: $kind) {
                        Text("支出").tag(CategoryKind.expense)
                        Text("收入").tag(CategoryKind.income)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                if let errorMessage {
                    Text(errorMessage)
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.danger)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 20)

            HStack {
                Button("取消") { dismiss() }
                    .buttonStyle(GhostButtonStyle())
                Spacer()
                Button {
                    Task {
                        saving = true
                        errorMessage = nil
                        do {
                            try await state.createCategory(name: name, kind: kind)
                            dismiss()
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                        saving = false
                    }
                } label: {
                    if saving { ProgressView().controlSize(.small) } else { Text("保存") }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(saving || name.trimmingCharacters(in: .whitespaces).isEmpty)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .background(Color.white.opacity(0.025))
        }
        .frame(width: 400)
        .background(Palette.inkElevated)
    }
}

/// Minimal wrapping layout for category chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 400
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > width, x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
