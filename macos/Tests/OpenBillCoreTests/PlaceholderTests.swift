import Testing
@testable import OpenBillCore

@Suite
struct MigrationResourceTests {
    @Test func migrationsAreBundled() throws {
        let files = try Migrations.sqlFiles()
        #expect(!files.isEmpty)
        #expect(files.first?.lastPathComponent == "001_init.sql")
    }
}
