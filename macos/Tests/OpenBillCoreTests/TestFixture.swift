import Foundation
@testable import OpenBillCore

enum FixtureError: Error {
    case missingAccount(String)
    case missingCategory(String)
}

struct Fixture {
    let root: URL
    let manager: PostgresManager
    let database: Database
    let store: LedgerStore

    static func make(name: String = UUID().uuidString) async throws -> Fixture {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenBillTests", isDirectory: true)
            .appendingPathComponent(name, isDirectory: true)
        let paths = AppPaths(root: root)
        let manager = PostgresManager(configuration: .init(paths: paths))
        try await manager.start()
        guard let port = manager.port, let credentials = manager.credentials else {
            throw PostgresError.notRunning
        }
        let database = Database(port: port, credentials: credentials)
        database.start()
        try await waitUntilReady(database)
        try await Migrations.apply(database: database)
        return Fixture(
            root: root,
            manager: manager,
            database: database,
            store: LedgerStore(database: database)
        )
    }

    static func waitUntilReady(_ database: Database) async throws {
        var lastError: Error?
        for _ in 0..<80 {
            do {
                _ = try await database.query("SELECT 1")
                return
            } catch {
                lastError = error
                try await Task.sleep(nanoseconds: 100_000_000)
            }
        }
        throw lastError ?? PostgresError.startTimedOut("database not ready")
    }

    func shutdown() async {
        await database.stop()
        manager.stop()
        try? FileManager.default.removeItem(at: root)
    }

    // MARK: - Convenience

    func makeAccount(_ name: String, currency: String = "CNY", initial: Decimal = 0) async throws -> Account {
        let id = try await store.createAccount(
            AccountDraft(name: name, type: .bank, currency: currency, initialBalance: initial)
        )
        let accounts = try await store.accounts()
        guard let account = accounts.first(where: { $0.id == id }) else {
            throw FixtureError.missingAccount(name)
        }
        return account
    }

    func categoryID(named name: String, kind: CategoryKind) async throws -> String {
        let categories = try await store.categories()
        guard let category = categories.first(where: { $0.name == name && $0.kind == kind }) else {
            throw FixtureError.missingCategory(name)
        }
        return category.id
    }
}

/// Creates a temporary embedded database, runs the body, then always shuts down.
func withFixture<T>(_ body: (Fixture) async throws -> T) async throws -> T {
    let fixture = try await Fixture.make()
    do {
        let result = try await body(fixture)
        await fixture.shutdown()
        return result
    } catch {
        await fixture.shutdown()
        throw error
    }
}
