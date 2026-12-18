import Foundation

/// UserDefaults-backed preferences for the update checker.
///
/// These are deliberately kept on this machine only (not in the ledger
/// database) because they describe the installed app, not the bookkeeping
/// data, and they must be readable before PostgreSQL finishes starting.
public enum UpdatePreferences {
    /// Mirrors `@AppStorage("update.checkEnabled")` in the settings screen.
    public static let enabledKey = "update.checkEnabled"
    public static let lastCheckKey = "update.lastCheckAt"

    /// Automatic checks run at most once per day.
    public static let automaticInterval: TimeInterval = 24 * 60 * 60

    /// Checking is on by default: a fresh install should notice new releases
    /// without the owner having to discover the setting first.
    public static func isEnabled(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: enabledKey) as? Bool ?? true
    }

    public static func lastCheckDate(defaults: UserDefaults = .standard) -> Date? {
        defaults.object(forKey: lastCheckKey) as? Date
    }

    public static func recordCheck(at date: Date = Date(), defaults: UserDefaults = .standard) {
        defaults.set(date, forKey: lastCheckKey)
    }

    /// Whether an automatic check may run now. A manual check ignores this.
    public static func shouldCheckAutomatically(
        now: Date = Date(),
        defaults: UserDefaults = .standard
    ) -> Bool {
        guard isEnabled(defaults: defaults) else { return false }
        guard let last = lastCheckDate(defaults: defaults) else { return true }
        return now.timeIntervalSince(last) >= automaticInterval
    }
}
