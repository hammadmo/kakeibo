import Foundation
import KakeiboKit

/// Everything `LimitsService` needs from Claude Code and Anthropic: the login,
/// a way to renew it, and the usage reading. The seam lets the self-test drive
/// the expired, renewed, signed-out, and 401 paths without the Keychain or network.
protocol ClaudeAccount: AnyObject {
    /// Claude Code's login, or nil when signed out.
    func login() async -> ClaudeLogin?
    /// Asks Claude Code to renew an expired token (one tiny Haiku call).
    func renewLogin() async
    /// GET /api/oauth/usage with the token: the HTTP status and body.
    func usage(token: String) async throws -> (status: Int, body: Data)
}

/// The real account: Claude Code's Keychain item, its CLI, and Anthropic's endpoint.
final class LiveClaudeAccount: ClaudeAccount {
    func login() async -> ClaudeLogin? { await ClaudeLogin.read() }

    func renewLogin() async {
        _ = await Task.detached(priority: .utility) { ClaudeCLI.renewLogin() }.value
    }

    func usage(token: String) async throws -> (status: Int, body: Data) {
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        request.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: request)
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
    }
}

/// Claude Code's OAuth login, read from its Keychain item. Never written or logged.
struct ClaudeLogin: Sendable {
    let accessToken: String
    let expiresAt: Date?

    var isExpired: Bool { expiresAt.map { $0 < .now } ?? false }

    /// Read through /usr/bin/security, as Claude Code itself does. The item trusts
    /// that tool, so macOS never asks for the Keychain password; reading it
    /// directly asked again each time Claude Code rewrote the item with a new token.
    static func read() async -> ClaudeLogin? {
        await Task.detached(priority: .utility) { parse(itemData()) }.value
    }

    nonisolated private static func itemData() -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        process.arguments = ["find-generic-password", "-s", "Claude Code-credentials", "-w"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? data : nil
    }

    nonisolated static func parse(_ data: Data?) -> ClaudeLogin? {
        guard let data,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let oauth = json["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String, !token.isEmpty,
              // An ended login stays in the item with a reason, like "time_limit".
              Self.isActive(oauth["loginEnded"])
        else { return nil }
        // 0 or missing means no known expiry (long-lived tokens); the server decides.
        let expires = (oauth["expiresAt"] as? NSNumber).flatMap { $0.doubleValue > 0 ? Date(timeIntervalSince1970: $0.doubleValue / 1000) : nil }
        return ClaudeLogin(accessToken: token, expiresAt: expires)
    }

    nonisolated private static func isActive(_ loginEnded: Any?) -> Bool {
        switch loginEnded {
        case nil, is NSNull: true
        case let flag as NSNumber: !flag.boolValue
        default: false
        }
    }
}
