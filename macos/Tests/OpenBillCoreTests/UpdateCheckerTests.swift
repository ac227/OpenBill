import Foundation
import Testing
@testable import OpenBillCore

// MARK: - Versions

@Suite struct AppVersionTests {
    @Test func acceptsTagsWithAndWithoutPrefix() throws {
        let prefixed = try #require(AppVersion("v1.2.0"))
        let plain = try #require(AppVersion("1.2.0"))
        #expect(prefixed == plain)
        #expect(prefixed.components == [1, 2, 0])
        #expect(prefixed.description == "1.2.0")
    }

    @Test func padsMissingComponents() throws {
        let short = try #require(AppVersion("1.2"))
        let long = try #require(AppVersion("1.2.0"))
        #expect(short == long)
        #expect(!(short < long))
        #expect(!(long < short))
    }

    @Test func comparesNumericallyNotLexically() throws {
        let older = try #require(AppVersion("1.9.9"))
        let newer = try #require(AppVersion("1.10.0"))
        #expect(older < newer)
        #expect(!(newer < older))
    }

    @Test func stableReleaseIsNewerThanPrerelease() throws {
        let beta = try #require(AppVersion("v1.2.0-beta"))
        let stable = try #require(AppVersion("1.2.0"))
        #expect(beta < stable)
        #expect(beta.prerelease == "beta")
        #expect(stable.prerelease == nil)
    }

    @Test func rejectsUnparseableTags() {
        #expect(AppVersion("") == nil)
        #expect(AppVersion("   ") == nil)
        #expect(AppVersion("v") == nil)
        #expect(AppVersion("beta") == nil)
        #expect(AppVersion("...") == nil)
    }
}

// MARK: - Release parsing

@Suite struct GitHubUpdateCheckerTests {
    private let checker = GitHubUpdateChecker()

    private func releaseData(
        tag: String,
        body: String = "修复若干问题",
        draft: Bool = false,
        prerelease: Bool = false,
        assets: [(name: String, url: String)] = [
            ("OpenBill.dmg", "https://github.com/ac227/OpenBill/releases/download/v1.2.0/OpenBill.dmg")
        ]
    ) -> Data {
        let assetJSON = assets
            .map { #"{"name":"\#($0.name)","browser_download_url":"\#($0.url)"}"# }
            .joined(separator: ",")
        let html = "https://github.com/ac227/OpenBill/releases/tag/\(tag)"
        let json = """
        {"tag_name":"\(tag)","body":"\(body)","html_url":"\(html)","draft":\(draft),"prerelease":\(prerelease),"assets":[\(assetJSON)]}
        """
        return Data(json.utf8)
    }

    @Test func reportsNewerReleaseWithNotesAndDMG() throws {
        let info = try checker.parseUpdate(
            from: releaseData(tag: "v1.2.0"),
            currentVersion: "1.0.0"
        )
        let update = try #require(info)
        #expect(update.currentVersion == "1.0.0")
        #expect(update.newVersion == "1.2.0")
        #expect(update.tagName == "v1.2.0")
        #expect(update.notes == "修复若干问题")
        #expect(update.downloadURL?.lastPathComponent == "OpenBill.dmg")
        #expect(update.releasePageURL?.lastPathComponent == "v1.2.0")
    }

    @Test func acceptsTagWithoutVPrefix() throws {
        let update = try #require(try checker.parseUpdate(
            from: releaseData(tag: "1.1.0"),
            currentVersion: "1.0.0"
        ))
        #expect(update.newVersion == "1.1.0")
    }

    @Test func sameOrOlderVersionsAreNotUpdates() throws {
        #expect(try checker.parseUpdate(from: releaseData(tag: "v1.0.0"), currentVersion: "1.0.0") == nil)
        #expect(try checker.parseUpdate(from: releaseData(tag: "v0.9.9"), currentVersion: "1.0.0") == nil)
    }

    @Test func ignoresDraftAndPrereleaseReleases() throws {
        #expect(try checker.parseUpdate(
            from: releaseData(tag: "v2.0.0", prerelease: true),
            currentVersion: "1.0.0"
        ) == nil)
        #expect(try checker.parseUpdate(
            from: releaseData(tag: "v2.0.0", draft: true),
            currentVersion: "1.0.0"
        ) == nil)
    }

    @Test func fallsBackToZipAndToleratesMissingAsset() throws {
        let zip = try #require(try checker.parseUpdate(
            from: releaseData(tag: "v1.1.0", assets: [("OpenBill.zip", "https://example.com/OpenBill.zip")]),
            currentVersion: "1.0.0"
        ))
        #expect(zip.downloadURL?.lastPathComponent == "OpenBill.zip")

        let none = try #require(try checker.parseUpdate(
            from: releaseData(tag: "v1.1.0", assets: []),
            currentVersion: "1.0.0"
        ))
        #expect(none.downloadURL == nil)
        #expect(none.releasePageURL != nil)
    }

    @Test func malformedPayloadThrows() {
        #expect(throws: (any Error).self) {
            _ = try checker.parseUpdate(from: Data("not json".utf8), currentVersion: "1.0.0")
        }
    }

    @Test func summarizesLongNotes() {
        let long = String(repeating: "a", count: 2_000)
        let summary = GitHubUpdateChecker.summarize(long)
        #expect(summary.count == 1_201)
        #expect(summary.hasSuffix("…"))
    }
}

// MARK: - Networking

final class UpdateStubURLProtocol: URLProtocol {
    static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private func makeUpdateSession(
    handler: @escaping (URLRequest) throws -> (HTTPURLResponse, Data)
) -> URLSession {
    UpdateStubURLProtocol.handler = handler
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [UpdateStubURLProtocol.self]
    return URLSession(configuration: configuration)
}

private func httpResponse(_ status: Int) -> HTTPURLResponse {
    HTTPURLResponse(
        url: URL(string: "https://api.github.com/repos/ac227/OpenBill/releases/latest")!,
        statusCode: status,
        httpVersion: nil,
        headerFields: nil
    )!
}

@Suite(.serialized) struct GitHubUpdateCheckerNetworkTests {
    @Test func sendsGitHubHeaders() async throws {
        let payload = Data(#"{"tag_name":"v9.9.9","body":"","assets":[]}"#.utf8)
        let session = makeUpdateSession { request in
            #expect(request.value(forHTTPHeaderField: "Accept") == "application/vnd.github+json")
            #expect(request.value(forHTTPHeaderField: "X-GitHub-Api-Version") == "2022-11-28")
            #expect(request.url?.path == "/repos/ac227/OpenBill/releases/latest")
            return (httpResponse(200), payload)
        }
        let info = try await GitHubUpdateChecker(session: session).latestUpdate(currentVersion: "1.0.0")
        #expect(info?.newVersion == "9.9.9")
    }

    @Test func missingReleaseIsNotAnError() async throws {
        let session = makeUpdateSession { _ in (httpResponse(404), Data()) }
        let info = try await GitHubUpdateChecker(session: session).latestUpdate(currentVersion: "1.0.0")
        #expect(info == nil)
    }

    @Test func rateLimitIsNotAnError() async throws {
        let session = makeUpdateSession { _ in (httpResponse(403), Data()) }
        let info = try await GitHubUpdateChecker(session: session).latestUpdate(currentVersion: "1.0.0")
        #expect(info == nil)
    }

    @Test func networkErrorsPropagateForCallerToSwallow() async {
        let session = makeUpdateSession { _ in throw URLError(.notConnectedToInternet) }
        await #expect(throws: (any Error).self) {
            _ = try await GitHubUpdateChecker(session: session).latestUpdate(currentVersion: "1.0.0")
        }
    }
}

// MARK: - Preferences

@Suite struct UpdatePreferencesTests {
    private func makeDefaults() -> UserDefaults {
        let suite = "OpenBillUpdateTests-\(UUID().uuidString)"
        return UserDefaults(suiteName: suite)!
    }

    @Test func enabledByDefault() {
        let defaults = makeDefaults()
        #expect(UpdatePreferences.isEnabled(defaults: defaults))
        #expect(UpdatePreferences.shouldCheckAutomatically(defaults: defaults))
    }

    @Test func switchOffDisablesAutomaticChecks() {
        let defaults = makeDefaults()
        defaults.set(false, forKey: UpdatePreferences.enabledKey)
        #expect(!UpdatePreferences.isEnabled(defaults: defaults))
        #expect(!UpdatePreferences.shouldCheckAutomatically(defaults: defaults))
    }

    @Test func automaticChecksAtMostOncePerDay() {
        let defaults = makeDefaults()
        let now = Date(timeIntervalSince1970: 1_000_000)
        UpdatePreferences.recordCheck(at: now, defaults: defaults)

        #expect(!UpdatePreferences.shouldCheckAutomatically(
            now: now.addingTimeInterval(23 * 60 * 60),
            defaults: defaults
        ))
        #expect(!UpdatePreferences.shouldCheckAutomatically(
            now: now.addingTimeInterval(24 * 60 * 60 - 1),
            defaults: defaults
        ))
        #expect(UpdatePreferences.shouldCheckAutomatically(
            now: now.addingTimeInterval(24 * 60 * 60),
            defaults: defaults
        ))
    }
}
