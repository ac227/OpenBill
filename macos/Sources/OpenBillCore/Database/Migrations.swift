import Foundation
import Logging
import PostgresNIO

public enum Migrations {
    public static func resourceDirectory() throws -> URL {
        guard let url = Bundle.module.url(forResource: "migrations", withExtension: nil) else {
            throw DatabaseError.migrationFailed(AppLocalization.string("找不到内置迁移脚本目录"))
        }
        return url
    }

    public static func sqlFiles() throws -> [URL] {
        let files = try FileManager.default.contentsOfDirectory(
            at: resourceDirectory(),
            includingPropertiesForKeys: nil
        )
        return files
            .filter { $0.pathExtension == "sql" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// Applies every migration file that has not been recorded yet. Each file
    /// runs in its own transaction together with its `schema_migrations` row,
    /// so a failure leaves both the schema and the bookkeeping untouched.
    public static func apply(
        database: Database,
        logger: Logger = Logger(label: "openbill.migrations")
    ) async throws {
        try await ensureMigrationTable(database: database)
        let appliedRows = try await database.query("SELECT filename FROM schema_migrations ORDER BY filename")
        let applied = Set(try appliedRows.map { try $0.string("filename") })

        for file in try sqlFiles() where !applied.contains(file.lastPathComponent) {
            logger.info("applying migration \(file.lastPathComponent)")
            let script = try String(contentsOf: file, encoding: .utf8)
            let statements = SQLScript.split(script)
            guard !statements.isEmpty else { continue }
            do {
                try await database.transaction { connection in
                    for statement in statements {
                        try await connection.execute(
                            PostgresQuery(unsafeSQL: statement),
                            logger: logger
                        )
                    }
                    let name = file.lastPathComponent
                    try await connection.execute(
                        "INSERT INTO schema_migrations(filename) VALUES (\(name))",
                        logger: logger
                    )
                }
            } catch {
                throw DatabaseError.migrationFailed(
                    "\(file.lastPathComponent): \(error.localizedDescription)"
                )
            }
        }
    }

    private static func ensureMigrationTable(database: Database) async throws {
        try await database.execute("""
            CREATE TABLE IF NOT EXISTS schema_migrations (
                filename text PRIMARY KEY,
                applied_at timestamptz NOT NULL DEFAULT now()
            )
            """)
    }
}
