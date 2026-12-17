import Foundation

// Compiled into the Mac companion and device launcher. Keep Apple's bundle
// versions numeric. Advance base only after incorporating upstream changes.
struct UpstreamSnapshot: Codable, Equatable {
    static let base = "f2c095aca2926d84627e39a36ff72ebec9ad3968"
    static let version = "1.12.3"
    static let display = version + "-apb.2"
    static let repository = "paulstraw/slashplayed"
    static let changes = URL(string: "https://github.com/\(repository)/compare/\(base)...main")!

    struct Comparison: Decodable {
        let ahead_by: Int
        let behind_by: Int
        let commits: [Commit]
        struct Commit: Decodable { let sha: String }
    }
    struct Release: Decodable { let tag_name: String }
    let tag: String
    let count: Int
    let revision: String
    let checked: Date

    var identity: String { "\(revision)-\(count)-\(tag)" }
    var hasUpdate: Bool {
        count > 0 || String(tag.drop(while: { $0 == "v" })).compare(Self.version, options: .numeric) == .orderedDescending
    }

    static func decode(_ comparison: Data, _ release: Data, now: Date) throws -> Self {
        let diff = try JSONDecoder().decode(Comparison.self, from: comparison)
        let info = try JSONDecoder().decode(Release.self, from: release)
        guard diff.behind_by == 0, diff.ahead_by >= 0, !info.tag_name.isEmpty,
              diff.ahead_by == 0 || !diff.commits.isEmpty else { throw URLError(.cannotParseResponse) }
        return Self(tag: info.tag_name, count: diff.ahead_by, revision: diff.commits.last?.sha ?? base, checked: now)
    }

    static func shouldCheck(lastAttempt: Date?, success: Date?, now: Date) -> Bool {
        guard let lastAttempt else { return true }
        let elapsed = now.timeIntervalSince(lastAttempt)
        let retryAfter: TimeInterval = (success ?? .distantPast) >= lastAttempt ? 86400 : 3600
        return elapsed < 0 || elapsed >= retryAfter
    }

    static func fetch(_ path: String) async throws -> Data {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repository)/\(path)")!,
                                 timeoutInterval: 15)
        request.setValue("Slashplayed-APB", forHTTPHeaderField: "User-Agent")
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if [403, 429].contains(http.statusCode) { throw URLError(.resourceUnavailable) }
        guard http.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    static func latest() async throws -> Self {
        let comparison = try await fetch("compare/\(base)...main")
        let release = try await fetch("releases/latest")
        return try decode(comparison, release, now: Date())
    }
}
