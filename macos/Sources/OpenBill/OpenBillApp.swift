import AppKit
import SwiftUI

@main
struct OpenBillApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @ViewState private var state = AppState()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(state)
                .environment(\.locale, state.displayLocale)
                .preferredColorScheme(.dark)
                .frame(minWidth: 1060, minHeight: 700)
                .task {
                    appDelegate.state = state
                    await state.start()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unifiedCompact)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("检查更新…") {
                    Task { await state.checkForUpdates(manual: true) }
                }
                .disabled(state.checkingForUpdates)
            }
            CommandGroup(replacing: .newItem) {
                Button("记一笔…") {
                    state.showEntry = true
                }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(!state.isReady)
            }
            CommandMenu("账本") {
                Button("刷新数据") {
                    Task { await state.refreshAll() }
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(!state.isReady)
                Divider()
                Button("打开数据目录") {
                    if let root = state.paths?.root {
                        NSWorkspace.shared.open(root)
                    }
                }
            }
        }

        Settings {
            SettingsView()
                .environment(state)
                .environment(\.locale, state.displayLocale)
                .preferredColorScheme(.dark)
                .frame(width: 660, height: 600)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var state: AppState?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        state?.stop()
    }
}
