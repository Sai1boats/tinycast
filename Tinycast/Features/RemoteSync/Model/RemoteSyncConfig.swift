import Foundation

struct RemoteSyncConfig: Equatable, Sendable {
    static let defaultServer = "https://101.132.115.46:60001"

    var isEnabled: Bool
    var serverURL: String
    var deviceName: String
    var pinnedCertSHA256: String
    var syncNotes: Bool
    var syncTodos: Bool

    var origin: URL? { Self.normalizedURL(serverURL) }
    var notesPWA: URL? { pwa(port: 60001) }
    var todosPWA: URL? { pwa(port: 60002) }

    static func normalizedURL(_ text: String) -> URL? {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var parts = URLComponents(string: raw), let scheme = parts.scheme?.lowercased(),
            let host = parts.host?.lowercased(), !host.isEmpty, parts.user == nil, parts.password == nil,
            parts.query == nil, parts.fragment == nil, ["", "/"].contains(parts.path),
            parts.port.map({ (1...65535).contains($0) }) ?? true,
            scheme == "https" || (scheme == "http" && ["127.0.0.1", "localhost", "[::1]"].contains(host))
        else { return nil }
        parts.scheme = scheme
        parts.host = host
        parts.path = ""
        return parts.url
    }

    static func fingerprint(_ text: String) -> String? {
        let compact = text.filter { !$0.isWhitespace && $0 != ":" }.lowercased()
        guard compact.utf8.count == 64,
            compact.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
        else { return nil }
        return compact
    }

    var credentialScope: String? {
        guard let origin else { return nil }
        if pinnedCertSHA256.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return origin.absoluteString
        }
        guard origin.scheme == "https", let pin = Self.fingerprint(pinnedCertSHA256) else { return nil }
        return origin.absoluteString + "#" + pin
    }

    private func pwa(port: Int) -> URL? {
        guard let origin, var parts = URLComponents(url: origin, resolvingAgainstBaseURL: false) else {
            return nil
        }
        if parts.port == 60001 || parts.port == 60002 { parts.port = port }
        return parts.url
    }
}
