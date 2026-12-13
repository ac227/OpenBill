import Foundation

/// All mutable runtime data lives outside the app bundle so the app can be
/// replaced/upgraded without touching the user's ledger.
public struct AppPaths: Sendable, Equatable {
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    public static func applicationSupport() throws -> AppPaths {
        // Lets tests and support staff run the app against a throwaway ledger
        // without touching the real data directory.
        if let override = ProcessInfo.processInfo.environment["OPENBILL_DATA_DIR"], !override.isEmpty {
            let expanded = (override as NSString).expandingTildeInPath
            return AppPaths(root: URL(fileURLWithPath: expanded, isDirectory: true))
        }
        let base = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        return AppPaths(root: base.appendingPathComponent("OpenBill", isDirectory: true))
    }

    public var pgdata: URL { root.appendingPathComponent("pgdata", isDirectory: true) }
    public var receipts: URL { root.appendingPathComponent("receipts", isDirectory: true) }
    public var backups: URL { root.appendingPathComponent("backups", isDirectory: true) }
    public var logs: URL { root.appendingPathComponent("logs", isDirectory: true) }
    public var credentials: URL { root.appendingPathComponent("credentials.json") }
    public var postgresLog: URL { logs.appendingPathComponent("postgres.log") }

    public func createDirectories() throws {
        let fm = FileManager.default
        for directory in [root, pgdata, receipts, backups, logs] {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
    }
}
