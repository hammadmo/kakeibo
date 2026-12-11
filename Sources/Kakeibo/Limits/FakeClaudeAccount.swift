import Foundation

/// A scripted `ClaudeAccount` for the self-test: a login, what renewing does to
/// it, and the usage endpoint's answer. Counts renewals and usage calls.
final class FakeClaudeAccount: ClaudeAccount {
    var current: ClaudeLogin?
    /// The login after a renewal; nil keeps `current` (Claude Code could not renew).
    var renewed: ClaudeLogin?
    var status = 200
    var body = Data(#"{"five_hour":{"utilization":30},"seven_day":{"utilization":10}}"#.utf8)
    private(set) var renewals = 0
    private(set) var usageCalls = 0

    init(_ login: ClaudeLogin?) { current = login }

    func login() async -> ClaudeLogin? { current }

    func renewLogin() async {
        renewals += 1
        if let renewed { current = renewed }
    }

    func usage(token: String) async throws -> (status: Int, body: Data) {
        usageCalls += 1
        return (status, body)
    }

    static let expired = ClaudeLogin(accessToken: "old", expiresAt: .now.addingTimeInterval(-60))
    static let fresh = ClaudeLogin(accessToken: "new", expiresAt: .now.addingTimeInterval(8 * 3600))
}
