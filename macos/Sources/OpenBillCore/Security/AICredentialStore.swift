import Foundation

/// Stores the AI API key in the app's data directory instead of the Keychain,
/// so rebuilding an ad-hoc signed app never triggers a Keychain prompt.
///
/// The file is created with `0600` permissions, the same protection used for
/// the embedded PostgreSQL credentials.
public enum AICredentialStore {
    public enum StoreError: LocalizedError {
        case dataDirectoryUnavailable

        public var errorDescription: String? {
            AppLocalization.string("应用数据目录尚未准备好，无法保存 AI 配置。")
        }
    }

    public static let fileName = "ai-credentials.json"

    public static func fileURL(in directory: URL) -> URL {
        directory.appendingPathComponent(fileName)
    }

    public static func read(from directory: URL?) -> String? {
        guard let directory else { return nil }
        let url = fileURL(in: directory)
        guard let data = try? Data(contentsOf: url),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let key = object["apiKey"] as? String else {
            return nil
        }
        return key
    }

    public static func save(_ value: String, in directory: URL?) throws {
        guard let directory else { throw StoreError.dataDirectoryUnavailable }
        let url = fileURL(in: directory)
        if value.isEmpty {
            try? FileManager.default.removeItem(at: url)
            return
        }

        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let data = try JSONSerialization.data(
            withJSONObject: ["apiKey": value],
            options: [.sortedKeys]
        )
        try data.write(to: url, options: [.atomic])
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: url.path
        )
    }
}
