import Foundation

// MARK: - Version

/// A tolerant version value used to compare the running app with a release tag.
///
/// Release tags in this repository are not entirely uniform: some carry a
/// leading `v` (`v1.2.0`) and some do not (`1.2.0`). The parser therefore
/// accepts both, ignores any suffix after the numeric part (for example
/// `1.2.0-beta` or `1.2.0+build.5`) and compares the dotted numbers.
public struct AppVersion: Comparable, Sendable, CustomStringConvertible {
    /// Numeric components, for example `[1, 2, 0]`.
    public let components: [Int]
    /// The text following the numeric part, such as `beta`, when present.
    public let prerelease: String?

    public init?(_ raw: String) {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        if value.first == "v" || value.first == "V" {
            value.removeFirst()
        }

        // Keep the leading `digits and dots` run; stop at the first other
        // character so tags like `v1.2.0-beta` or `1.2.0 (build 3)` parse.
        var numeric = ""
        var remainder = Substring(value)
        for index in value.indices {
            let character = value[index]
            if character.isNumber || character == "." {
                numeric.append(character)
                remainder = value[value.index(after: index)...]
            } else {
                remainder = value[index...]
                break
            }
        }

        let parts = numeric.split(separator: ".", omittingEmptySubsequences: true)
        guard !parts.isEmpty else { return nil }

        var components: [Int] = []
        for part in parts {
            guard let number = Int(part) else { return nil }
            components.append(number)
        }

        let suffix = String(remainder).trimmingCharacters(in: CharacterSet(charactersIn: "-+. "))
        self.components = components
        self.prerelease = suffix.isEmpty ? nil : suffix
    }

    public var description: String {
        var value = components.map(String.init).joined(separator: ".")
        if let prerelease {
            value += "-\(prerelease)"
        }
        return value
    }

    private static func padded(_ version: AppVersion, count: Int) -> [Int] {
        version.components + Array(repeating: 0, count: max(0, count - version.components.count))
    }

    public static func == (lhs: AppVersion, rhs: AppVersion) -> Bool {
        let count = max(lhs.components.count, rhs.components.count)
        guard padded(lhs, count: count) == padded(rhs, count: count) else { return false }
        return lhs.prerelease == rhs.prerelease
    }

    public static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        let count = max(lhs.components.count, rhs.components.count)
        let left = padded(lhs, count: count)
        let right = padded(rhs, count: count)
        for index in 0..<count where left[index] != right[index] {
            return left[index] < right[index]
        }
        switch (lhs.prerelease, rhs.prerelease) {
        case (nil, nil):
            return false
        case (nil, _):
            // A stable release is newer than a prerelease of the same number.
            return false
        case (_, nil):
            return true
        case let (leftSuffix?, rightSuffix?):
            return leftSuffix < rightSuffix
        }
    }
}

// MARK: - Update information

/// Describes an available release, ready to show in the UI.
public struct UpdateInfo: Identifiable, Sendable, Equatable {
    public let currentVersion: String
    public let newVersion: String
    public let tagName: String
    public let notes: String
    public let downloadURL: URL?
    public let releasePageURL: URL?

    public var id: String { tagName }

    public init(
        currentVersion: String,
        newVersion: String,
        tagName: String,
        notes: String,
        downloadURL: URL?,
        releasePageURL: URL?
    ) {
        self.currentVersion = currentVersion
        self.newVersion = newVersion
        self.tagName = tagName
        self.notes = notes
        self.downloadURL = downloadURL
        self.releasePageURL = releasePageURL
    }
}

// MARK: - Checker

public protocol UpdateChecking: Sendable {
    /// Returns the newer release, or `nil` when the app is current or the
    /// remote version cannot be parsed.
    func latestUpdate(currentVersion: String) async throws -> UpdateInfo?
}

/// Reads the latest published GitHub Release for a repository.
///
/// Any failure (no network, rate limiting, no release, malformed payload) is
/// surfaced by throwing or by returning `nil`; callers are expected to stay
/// silent so a check never interrupts the user.
public struct GitHubUpdateChecker: UpdateChecking {
    public static let defaultRepository = "ac227/OpenBill"
    public static let releasesAPI = "https://api.github.com"

    private let repository: String
    private let session: URLSession
    private let userAgent: String

    public init(
        repository: String = GitHubUpdateChecker.defaultRepository,
        session: URLSession = .shared,
        userAgent: String = "OpenBill"
    ) {
        self.repository = repository
        self.session = session
        self.userAgent = userAgent
    }

    public func latestUpdate(currentVersion: String) async throws -> UpdateInfo? {
        guard let data = try await fetchLatestReleaseData() else { return nil }
        return try parseUpdate(from: data, currentVersion: currentVersion)
    }

    /// Exposed for tests: turns a GitHub Releases payload into `UpdateInfo`.
    public func parseUpdate(from data: Data, currentVersion: String) throws -> UpdateInfo? {
        guard let current = AppVersion(currentVersion) else { return nil }
        let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
        guard !release.isDraft, !release.isPrerelease else { return nil }
        guard let remote = AppVersion(release.tagName) else { return nil }
        guard remote > current else { return nil }

        let asset = release.assets.first { $0.name.lowercased().hasSuffix(".dmg") }
            ?? release.assets.first { $0.name.lowercased().hasSuffix(".zip") }

        return UpdateInfo(
            currentVersion: current.description,
            newVersion: remote.description,
            tagName: release.tagName,
            notes: Self.summarize(release.body),
            downloadURL: asset?.browserDownloadURL,
            releasePageURL: release.htmlURL
        )
    }

    private func fetchLatestReleaseData() async throws -> Data? {
        guard let url = URL(string: "\(Self.releasesAPI)/repos/\(repository)/releases/latest") else {
            return nil
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { return nil }
        // 404 means no release yet; 403/429 mean rate limiting. Both are
        // treated as "nothing to report", never as a user-facing error.
        guard http.statusCode == 200 else { return nil }
        return data
    }

    /// Keeps the dialog readable by trimming long changelogs.
    static func summarize(_ body: String?, limit: Int = 1200) -> String {
        guard let body else { return "" }
        let trimmed = body
            .replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > limit else { return trimmed }
        let end = trimmed.index(trimmed.startIndex, offsetBy: limit)
        return trimmed[..<end].trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }
}

// MARK: - Decoding

struct GitHubRelease: Decodable, Sendable {
    let tagName: String
    let body: String?
    let htmlURL: URL?
    let isDraft: Bool
    let isPrerelease: Bool
    let assets: [Asset]

    struct Asset: Decodable, Sendable {
        let name: String
        let browserDownloadURL: URL?

        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
        }
    }

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case body
        case htmlURL = "html_url"
        case isDraft = "draft"
        case isPrerelease = "prerelease"
        case assets
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        tagName = try container.decode(String.self, forKey: .tagName)
        body = try container.decodeIfPresent(String.self, forKey: .body)
        htmlURL = try container.decodeIfPresent(URL.self, forKey: .htmlURL)
        isDraft = try container.decodeIfPresent(Bool.self, forKey: .isDraft) ?? false
        isPrerelease = try container.decodeIfPresent(Bool.self, forKey: .isPrerelease) ?? false
        assets = try container.decodeIfPresent([Asset].self, forKey: .assets) ?? []
    }
}
