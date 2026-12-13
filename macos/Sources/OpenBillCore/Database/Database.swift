import Foundation
import Logging
import PostgresNIO

public enum DatabaseError: LocalizedError {
    case notStarted
    case migrationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .notStarted:
            return AppLocalization.string("数据库尚未启动")
        case .migrationFailed(let message):
            return AppLocalization.format("数据库迁移失败：%@", message)
        }
    }
}

/// Thin async facade over PostgresNIO's pooled client. All reads/writes in the
/// app go through this type.
public final class Database: @unchecked Sendable {
    public let client: PostgresClient
    public let logger: Logger
    private var runTask: Task<Void, Never>?
    private let lock = NSLock()

    public init(
        host: String = "127.0.0.1",
        port: Int,
        credentials: PostgresCredentials,
        logger: Logger = Logger(label: "openbill.database")
    ) {
        var config = PostgresClient.Configuration(
            host: host,
            port: port,
            username: credentials.username,
            password: credentials.password,
            database: credentials.database,
            tls: .disable
        )
        config.options.minimumConnections = 1
        config.options.maximumConnections = 8
        self.client = PostgresClient(configuration: config, backgroundLogger: logger)
        self.logger = logger
    }

    /// Starts the client's connection pool. `PostgresClient.run()` never
    /// returns while the client is alive, so it lives in a background task.
    public func start() {
        lock.lock()
        defer { lock.unlock() }
        guard runTask == nil else { return }
        let client = self.client
        runTask = Task { await client.run() }
    }

    public func stop() async {
        lock.lock()
        let task = runTask
        runTask = nil
        lock.unlock()
        task?.cancel()
    }

    // MARK: - Query helpers

    @discardableResult
    public func query(_ query: PostgresQuery) async throws -> [PostgresRow] {
        guard runTask != nil else { throw DatabaseError.notStarted }
        let sequence = try await client.query(query, logger: logger)
        var rows: [PostgresRow] = []
        rows.reserveCapacity(16)
        for try await row in sequence {
            rows.append(row)
        }
        return rows
    }

    public func execute(_ query: PostgresQuery) async throws {
        _ = try await self.query(query)
    }

    /// Runs `body` on a single leased connection with an open transaction.
    public func transaction<T: Sendable>(
        _ body: (PostgresConnection) async throws -> T
    ) async throws -> T {
        guard runTask != nil else { throw DatabaseError.notStarted }
        return try await client.withTransaction(logger: logger) { connection in
            try await body(connection)
        }
    }
}

// MARK: - Connection helpers

public extension PostgresConnection {
    /// Collects a row sequence into an array so callers can decode outside the
    /// connection's stream lifetime.
    func rows(_ query: PostgresQuery, logger: Logger) async throws -> [PostgresRow] {
        let sequence = try await self.query(query, logger: logger)
        var rows: [PostgresRow] = []
        rows.reserveCapacity(16)
        for try await row in sequence {
            rows.append(row)
        }
        return rows
    }
}

// MARK: - Convenient typed accessors

public extension PostgresRow {
    func string(_ column: String) throws -> String {
        try self.makeRandomAccess()[column].decode(String.self)
    }

    func optionalString(_ column: String) throws -> String? {
        try self.makeRandomAccess()[column].decode(String?.self)
    }

    func int(_ column: String) throws -> Int {
        try self.makeRandomAccess()[column].decode(Int.self)
    }

    func int64(_ column: String) throws -> Int64 {
        try self.makeRandomAccess()[column].decode(Int64.self)
    }

    func bool(_ column: String) throws -> Bool {
        try self.makeRandomAccess()[column].decode(Bool.self)
    }

    func decimal(_ column: String) throws -> Decimal {
        try self.makeRandomAccess()[column].decode(Decimal.self)
    }

    func optionalDecimal(_ column: String) throws -> Decimal? {
        try self.makeRandomAccess()[column].decode(Decimal?.self)
    }

    func date(_ column: String) throws -> Date {
        try self.makeRandomAccess()[column].decode(Date.self)
    }

    func optionalDate(_ column: String) throws -> Date? {
        try self.makeRandomAccess()[column].decode(Date?.self)
    }
}
