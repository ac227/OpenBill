import Darwin
import Foundation
import Logging
import PostgresNIO
import Security

public enum PostgresError: LocalizedError {
    case binariesNotFound(String)
    case initializationFailed(String)
    case startFailed(String)
    case startTimedOut(String)
    case notRunning
    case credentialsMissing

    public var errorDescription: String? {
        switch self {
        case .binariesNotFound(let detail):
            return AppLocalization.format("找不到内置 PostgreSQL：%@", detail)
        case .initializationFailed(let detail):
            return AppLocalization.format("初始化数据库失败：%@", detail)
        case .startFailed(let detail):
            return AppLocalization.format("启动数据库失败：%@", detail)
        case .startTimedOut(let detail):
            return AppLocalization.format("数据库启动超时：%@", detail)
        case .notRunning:
            return AppLocalization.string("数据库未运行")
        case .credentialsMissing:
            return AppLocalization.string("数据库凭据文件缺失，请从备份恢复或重新初始化数据目录")
        }
    }
}

public struct PostgresCredentials: Codable, Sendable {
    public var username: String
    public var password: String
    public var database: String
}

/// Owns the embedded PostgreSQL server process: initdb on first launch,
/// start/stop, health checks and crash recovery.
public final class PostgresManager: @unchecked Sendable {
    public struct Configuration: Sendable {
        public var paths: AppPaths
        public var binaryDirectory: URL?
        public var databaseName: String
        public var username: String
        public var logger: Logger

        public init(
            paths: AppPaths,
            binaryDirectory: URL? = nil,
            databaseName: String = "openbill",
            username: String = "openbill",
            logger: Logger = Logger(label: "openbill.postgres")
        ) {
            self.paths = paths
            self.binaryDirectory = binaryDirectory
            self.databaseName = databaseName
            self.username = username
            self.logger = logger
        }
    }

    public let configuration: Configuration
    public private(set) var port: Int?
    public private(set) var credentials: PostgresCredentials?

    private var process: Process?
    private let lock = NSLock()

    public init(configuration: Configuration) {
        self.configuration = configuration
    }

    // MARK: - Binary discovery

    public static func resolveBinaryDirectory(explicit: URL? = nil) throws -> URL {
        let fm = FileManager.default
        var candidates: [URL] = []

        if let explicit {
            candidates.append(explicit)
        }
        if let env = ProcessInfo.processInfo.environment["OPENBILL_PG_BIN"], !env.isEmpty {
            candidates.append(URL(fileURLWithPath: env, isDirectory: true))
        }
        if let resource = Bundle.main.resourceURL {
            // The distributed app ships one universal PostgreSQL build.
            candidates.append(resource.appendingPathComponent("postgres/bin", isDirectory: true))
            candidates.append(resource.appendingPathComponent("postgres", isDirectory: true))
            // Architecture-specific layout used by older development builds.
            candidates.append(resource.appendingPathComponent("postgres/\(architectureName)/bin", isDirectory: true))
            candidates.append(resource.appendingPathComponent("postgres/\(architectureName)", isDirectory: true))
        }
        candidates.append(contentsOf: [
            URL(fileURLWithPath: "/opt/homebrew/opt/postgresql@16/bin", isDirectory: true),
            URL(fileURLWithPath: "/opt/homebrew/opt/postgresql@17/bin", isDirectory: true),
            URL(fileURLWithPath: "/opt/homebrew/opt/postgresql@18/bin", isDirectory: true),
            URL(fileURLWithPath: "/usr/local/opt/postgresql@16/bin", isDirectory: true),
            URL(fileURLWithPath: "/opt/homebrew/bin", isDirectory: true),
            URL(fileURLWithPath: "/usr/local/bin", isDirectory: true)
        ])

        for candidate in candidates {
            let initdb = candidate.appendingPathComponent("initdb")
            if fm.isExecutableFile(atPath: initdb.path) {
                return candidate
            }
        }
        throw PostgresError.binariesNotFound("已检查：\(candidates.map(\.path).joined(separator: ", "))")
    }

    public static var architectureName: String {
        #if arch(arm64)
        return "arm64"
        #else
        return "x86_64"
        #endif
    }

    // MARK: - Lifecycle

    /// Prepares the data directory (initdb on first launch) and starts the server.
    public func start() async throws {
        try configuration.paths.createDirectories()

        let binaryDirectory = try Self.resolveBinaryDirectory(explicit: configuration.binaryDirectory)

        if !FileManager.default.fileExists(atPath: configuration.paths.pgdata.appendingPathComponent("PG_VERSION").path) {
            try initializeCluster(binaryDirectory: binaryDirectory)
        }

        credentials = try loadCredentials()
        guard let credentials else { throw PostgresError.credentialsMissing }

        if let runningPort = runningServerPort(binaryDirectory: binaryDirectory) {
            port = runningPort
            configuration.logger.info("embedded postgres already running on port \(runningPort)")
            return
        }

        try removeStalePidFile()

        let chosenPort = try Self.findFreePort()
        try launchServer(binaryDirectory: binaryDirectory, port: chosenPort)
        try await prepareServer(port: chosenPort, credentials: credentials)
        port = chosenPort
        configuration.logger.info("embedded postgres started on 127.0.0.1:\(chosenPort)")
    }

    /// Stops the server gracefully, escalating to signals if necessary.
    public func stop() {
        lock.lock()
        defer { lock.unlock() }

        guard let binaryDirectory = try? Self.resolveBinaryDirectory(explicit: configuration.binaryDirectory) else {
            process?.terminate()
            process = nil
            port = nil
            return
        }

        let pgCtl = binaryDirectory.appendingPathComponent("pg_ctl").path
        _ = try? run(pgCtl, [
            "-D", configuration.paths.pgdata.path,
            "-m", "fast",
            "-w",
            "-t", "15",
            "stop"
        ])

        if let process, process.isRunning {
            process.terminate()
            let deadline = Date().addingTimeInterval(10)
            while process.isRunning && Date() < deadline {
                Thread.sleep(forTimeInterval: 0.1)
            }
            if process.isRunning {
                kill(process.processIdentifier, SIGKILL)
            }
        }
        process = nil
        port = nil
        configuration.logger.info("embedded postgres stopped")
    }

    public var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        if let process { return process.isRunning }
        return false
    }

    /// Connection settings for PostgresNIO.
    public func connectionInfo() throws -> (port: Int, credentials: PostgresCredentials) {
        guard let port, let credentials else { throw PostgresError.notRunning }
        return (port, credentials)
    }

    // MARK: - Cluster setup

    private func initializeCluster(binaryDirectory: URL) throws {
        configuration.logger.info("initializing embedded postgres cluster at \(configuration.paths.pgdata.path)")
        let password = Self.randomPassword()
        let passwordFile = configuration.paths.logs.appendingPathComponent(".initdb-password")
        try password.write(to: passwordFile, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: passwordFile) }

        let result = try run(binaryDirectory.appendingPathComponent("initdb").path, [
            "-D", configuration.paths.pgdata.path,
            "-U", configuration.username,
            "--pwfile=\(passwordFile.path)",
            "--auth-local=trust",
            "--auth-host=scram-sha-256",
            "--encoding=UTF8",
            "--locale=C"
        ])
        guard result.status == 0 else {
            throw PostgresError.initializationFailed(result.stderr.isEmpty ? result.stdout : result.stderr)
        }

        let credentials = PostgresCredentials(
            username: configuration.username,
            password: password,
            database: configuration.databaseName
        )
        try saveCredentials(credentials)
        self.credentials = credentials
    }

    private func loadCredentials() throws -> PostgresCredentials? {
        let url = configuration.paths.credentials
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(PostgresCredentials.self, from: data)
    }

    private func saveCredentials(_ credentials: PostgresCredentials) throws {
        let data = try JSONEncoder().encode(credentials)
        let directory = configuration.paths.credentials.deletingLastPathComponent()
        let temp = directory.appendingPathComponent("credentials.json.tmp")
        try data.write(to: temp, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temp.path)
        _ = try? FileManager.default.removeItem(at: configuration.paths.credentials)
        try FileManager.default.moveItem(at: temp, to: configuration.paths.credentials)
    }

    // MARK: - Running server

    private func launchServer(binaryDirectory: URL, port: Int) throws {
        let logURL = configuration.paths.postgresLog
        if !FileManager.default.fileExists(atPath: logURL.path) {
            FileManager.default.createFile(atPath: logURL.path, contents: nil)
        }
        let logHandle = try FileHandle(forWritingTo: logURL)
        try logHandle.seekToEnd()

        let process = Process()
        process.executableURL = binaryDirectory.appendingPathComponent("postgres")
        process.arguments = [
            "-D", configuration.paths.pgdata.path,
            "-p", String(port),
            "-c", "listen_addresses=127.0.0.1",
            "-c", "unix_socket_directories=",
            "-c", "logging_collector=off",
            "-c", "log_min_messages=warning"
        ]
        process.standardOutput = logHandle
        process.standardError = logHandle
        var environment = ProcessInfo.processInfo.environment
        // macOS refuses to start the postmaster if locale initialization makes
        // the process multithreaded; a valid explicit locale avoids that.
        environment["LC_ALL"] = "C"
        environment["LANG"] = "C"
        process.environment = environment
        do {
            try process.run()
        } catch {
            throw PostgresError.startFailed(error.localizedDescription)
        }
        self.process = process
    }

    /// Waits for the postmaster to accept authenticated connections and makes
    /// sure the application database exists. Uses PostgresNIO directly because
    /// the embedded distribution does not include `pg_isready` or `psql`.
    private func prepareServer(port: Int, credentials: PostgresCredentials) async throws {
        // PostgresNIO waits out its 10 second connect timeout when the
        // postmaster is not listening yet, so poll the socket first; refused
        // connections come back immediately.
        let listenDeadline = Date().addingTimeInterval(30)
        while Date() < listenDeadline {
            if let process, !process.isRunning {
                throw PostgresError.startFailed(
                    AppLocalization.format("postgres 进程已退出，日志：%@", configuration.paths.postgresLog.path)
                )
            }
            if Self.canConnect(port: port) { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        guard Self.canConnect(port: port) else {
            throw PostgresError.startTimedOut(
                AppLocalization.format("数据库没有开始监听，日志：%@", configuration.paths.postgresLog.path)
            )
        }

        var clientConfiguration = PostgresClient.Configuration(
            host: "127.0.0.1",
            port: port,
            username: credentials.username,
            password: credentials.password,
            database: "postgres",
            tls: .disable
        )
        clientConfiguration.options.minimumConnections = 1
        clientConfiguration.options.maximumConnections = 1
        let client = PostgresClient(configuration: clientConfiguration, backgroundLogger: configuration.logger)
        let runTask = Task { await client.run() }
        defer { runTask.cancel() }

        let deadline = Date().addingTimeInterval(30)
        var lastError = ""
        while Date() < deadline {
            if let process, !process.isRunning {
                throw PostgresError.startFailed(
                    AppLocalization.format("postgres 进程已退出，日志：%@", configuration.paths.postgresLog.path)
                )
            }
            do {
                for try await _ in try await client.query("SELECT 1", logger: self.configuration.logger) {
                    try await ensureDatabase(client: client, credentials: credentials)
                    return
                }
            } catch {
                lastError = error.localizedDescription
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
        }
        throw PostgresError.startTimedOut(
            AppLocalization.format("%@，日志：%@", lastError, configuration.paths.postgresLog.path)
        )
    }

    private func ensureDatabase(client: PostgresClient, credentials: PostgresCredentials) async throws {
        var exists = false
        for try await _ in try await client.query(
            "SELECT 1 FROM pg_database WHERE datname = \(credentials.database)",
            logger: configuration.logger
        ) {
            exists = true
        }
        guard !exists else { return }

        let database = credentials.database.replacingOccurrences(of: "\"", with: "\"\"")
        let owner = credentials.username.replacingOccurrences(of: "\"", with: "\"\"")
        let statement = "CREATE DATABASE \"\(database)\" OWNER \"\(owner)\""
        for try await _ in try await client.query(
            PostgresQuery(unsafeSQL: statement),
            logger: configuration.logger
        ) {}
    }

    private func runningServerPort(binaryDirectory: URL) -> Int? {
        let pidFile = configuration.paths.pgdata.appendingPathComponent("postmaster.pid")
        guard let contents = try? String(contentsOf: pidFile, encoding: .utf8) else { return nil }
        let lines = contents.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard lines.count >= 4 else { return nil }
        guard let pid = Int32(lines[0]), kill(pid, 0) == 0 else { return nil }
        return Int(lines[3])
    }

    private func removeStalePidFile() throws {
        let pidFile = configuration.paths.pgdata.appendingPathComponent("postmaster.pid")
        guard FileManager.default.fileExists(atPath: pidFile.path) else { return }
        if let contents = try? String(contentsOf: pidFile, encoding: .utf8),
           let pid = Int32(contents.split(separator: "\n").first ?? ""),
           kill(pid, 0) == 0 {
            throw PostgresError.startFailed(
                AppLocalization.format("另一个 OpenBill 实例正在使用该数据目录（pid %lld）", pid)
            )
        }
        try FileManager.default.removeItem(at: pidFile)
    }

    // MARK: - Helpers

    private struct ProcessResult {
        var status: Int32
        var stdout: String
        var stderr: String
    }

    @discardableResult
    private func run(_ executable: String, _ arguments: [String], environment: [String: String] = [:]) throws -> ProcessResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        var env = ProcessInfo.processInfo.environment
        for (key, value) in environment { env[key] = value }
        if env["LC_ALL"] == nil { env["LC_ALL"] = "C" }
        process.environment = env

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        do {
            try process.run()
        } catch {
            throw PostgresError.startFailed(
                AppLocalization.format("无法运行 %@：%@", executable, error.localizedDescription)
            )
        }
        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return ProcessResult(
            status: process.terminationStatus,
            stdout: String(decoding: outData, as: UTF8.self),
            stderr: String(decoding: errData, as: UTF8.self)
        )
    }

    private static func randomPassword() -> String {
        var bytes = [UInt8](repeating: 0, count: 24)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    /// Cheap non-blocking TCP probe used before handing the port to
    /// PostgresNIO's connection pool.
    private static func canConnect(port: Int) -> Bool {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return false }
        defer { close(descriptor) }

        let flags = fcntl(descriptor, F_GETFL, 0)
        _ = fcntl(descriptor, F_SETFL, flags | O_NONBLOCK)

        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = UInt16(port).bigEndian
        address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if result == 0 { return true }
        guard errno == EINPROGRESS else { return false }

        var event = pollfd(fd: descriptor, events: Int16(POLLOUT), revents: 0)
        let pollResult = poll(&event, 1, 200)
        return pollResult == 1 && (Int32(event.revents) & POLLOUT) != 0
    }

    private static func findFreePort() throws -> Int {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw PostgresError.startFailed(AppLocalization.string("无法创建套接字")) }
        defer { close(fd) }

        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let bindResult = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else { throw PostgresError.startFailed(AppLocalization.string("无法绑定临时端口")) }

        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameResult = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(fd, $0, &length)
            }
        }
        guard nameResult == 0 else { throw PostgresError.startFailed(AppLocalization.string("无法读取临时端口")) }
        return Int(UInt16(bigEndian: address.sin_port))
    }
}
