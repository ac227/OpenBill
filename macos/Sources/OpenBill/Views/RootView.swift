import SwiftUI
import OpenBillCore

struct RootView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        ZStack {
            AppBackground()
            switch state.phase {
            case .starting:
                StartingView()
            case .failed(let message):
                FailureView(message: message)
            case .ready:
                MainView()
            }
        }
        .animation(.easeInOut(duration: 0.2), value: state.phase)
    }
}

private struct StartingView: View {
    @ViewState private var pulse = false

    var body: some View {
        VStack(spacing: 22) {
            ZStack {
                Circle()
                    .fill(Palette.mint.opacity(0.16))
                    .frame(width: 84, height: 84)
                    .scaleEffect(pulse ? 1.08 : 0.94)
                Image(systemName: "dollarsign.circle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(Palette.mint)
            }
            VStack(spacing: 6) {
                Text("OpenBill")
                    .font(.system(size: 28, weight: .black))
                Text("正在启动本地账本…")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.secondaryText)
            }
            ProgressView()
                .controlSize(.small)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }
}

private struct FailureView: View {
    @Environment(AppState.self) private var state
    let message: String
    @ViewState private var retrying = false

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 38))
                .foregroundStyle(Palette.orange)
            Text("账本启动失败")
                .font(.system(size: 24, weight: .black))
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(Palette.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 520)
                .textSelection(.enabled)
            HStack(spacing: 10) {
                Button {
                    retrying = true
                    Task {
                        await state.retryStart()
                        retrying = false
                    }
                } label: {
                    if retrying {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("重试")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(retrying)

                Button("打开日志") {
                    if let log = state.paths?.logs {
                        NSWorkspace.shared.open(log)
                    }
                }
                .buttonStyle(GhostButtonStyle())

                Button("打开数据目录") {
                    if let root = state.paths?.root {
                        NSWorkspace.shared.open(root)
                    }
                }
                .buttonStyle(GhostButtonStyle())
            }
        }
        .padding(40)
        .panel(padding: 36)
    }
}
