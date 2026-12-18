import OpenBillCore
import SwiftUI

/// Shown when a newer GitHub release is available. Closing it leaves the app
/// untouched; the download button reveals the DMG and lets the user install.
struct UpdateSheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss

    let info: UpdateInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(Palette.mint)
                VStack(alignment: .leading, spacing: 3) {
                    Text("发现新版本")
                        .font(.system(size: 20, weight: .black))
                    Text("\(info.currentVersion) → \(info.newVersion)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.secondaryText)
                }
                Spacer()
            }

            VStack(alignment: .leading, spacing: 6) {
                FieldLabel("发布说明")
                ScrollView {
                    Text(info.notes.isEmpty ? "此版本没有提供发布说明。" : info.notes)
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.secondaryText)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 200)
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.white.opacity(0.045))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
                )
            }

            if let message = state.updateDownloadMessage {
                Text(message)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.mint)
                    .lineLimit(2)
            }
            if let error = state.updateDownloadError {
                Text(error)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.danger)
                    .lineLimit(2)
            }

            Text("下载完成后会自动打开 DMG，将 OpenBill 拖入「应用程序」即可。若系统提示「无法验证开发者」，请右键点击 App 选择「打开」。")
                .font(.system(size: 10))
                .foregroundStyle(Palette.tertiaryText)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Button("稍后") {
                    dismiss()
                }
                .buttonStyle(GhostButtonStyle())

                Spacer()

                Button {
                    Task { await state.downloadUpdate(info) }
                } label: {
                    if state.isDownloadingUpdate {
                        ProgressView().controlSize(.small)
                    } else {
                        Label(info.downloadURL == nil ? "打开发布页面" : "下载更新", systemImage: "arrow.down.circle")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(state.isDownloadingUpdate)
            }
        }
        .padding(24)
        .frame(width: 460)
        .background(Palette.inkElevated)
    }
}
