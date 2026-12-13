import Foundation

/// Runtime localization shared by the app and OpenBillCore.
///
/// SwiftUI's `Text` resolves `LocalizedStringKey`s against the environment
/// locale, but strings built in Swift (`String`, errors, status messages) need
/// an explicit lookup. `AppState` updates `locale` whenever settings change.
public enum AppLocalization {
    public nonisolated(unsafe) static var locale: Locale = Locale(identifier: "zh-CN")

    /// Looks up `key` in the app bundle for the current language.
    /// Missing entries fall back to the key itself, which is the Chinese source.
    public static func string(_ key: String) -> String {
        bundle.localizedString(forKey: key, value: key, table: nil)
    }

    /// Looks up a format string and fills it with `arguments`.
    public static func format(_ key: String, _ arguments: CVarArg...) -> String {
        let format = string(key)
        guard !arguments.isEmpty else { return format }
        return String(format: format, locale: locale, arguments: arguments)
    }

    private static var bundle: Bundle {
        let identifier = locale.identifier
        let folder: String
        if identifier.hasPrefix("zh") {
            folder = "zh-Hans"
        } else {
            folder = locale.language.languageCode?.identifier ?? "en"
        }
        guard let path = Bundle.main.path(forResource: folder, ofType: "lproj"),
              let bundle = Bundle(path: path) else {
            return .main
        }
        return bundle
    }
}
