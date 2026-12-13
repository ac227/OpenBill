import Foundation

/// Stores receipt images outside the database. The database only keeps the
/// file name, which keeps backups small and portable.
public struct ReceiptStore: Sendable {
    public let directory: URL

    public init(directory: URL) throws {
        self.directory = directory
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
    }

    public func save(data: Data, fileExtension: String) throws -> String {
        let ext = fileExtension.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let allowed = ["jpg", "jpeg", "png", "webp", "gif", "heic"]
        guard allowed.contains(ext) else {
            throw ReceiptError.unsupportedFormat(ext)
        }
        let name = "\(UUID().uuidString).\(ext)"
        let url = directory.appendingPathComponent(name)
        try data.write(to: url, options: .atomic)
        return name
    }

    public func save(copying source: URL) throws -> String {
        let data = try Data(contentsOf: source)
        return try save(data: data, fileExtension: source.pathExtension)
    }

    /// Accepts plain file names as well as older path-shaped values such as
    /// `/uploads/12345.jpg`.
    public func url(for storedPath: String) -> URL {
        let name = (storedPath as NSString).lastPathComponent
        return directory.appendingPathComponent(name)
    }

    public func exists(_ storedPath: String) -> Bool {
        FileManager.default.fileExists(atPath: url(for: storedPath).path)
    }
}

public enum ReceiptError: LocalizedError {
    case unsupportedFormat(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedFormat(let ext):
            return AppLocalization.format("不支持的图片格式：%@", ext)
        }
    }
}
