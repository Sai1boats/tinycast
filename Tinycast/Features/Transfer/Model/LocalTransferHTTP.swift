import Foundation

enum LocalTransferHTTP {
    static let headerLimit = 8 * 1024
    static let headerEnd = Data([13, 10, 13, 10])
    static let requestHeader = "x-tinycast-transfer"

    enum Route: Sendable {
        case page
        case items
        case text(UUID)
        case file(UUID)
        case preview(UUID)
        case upload(LocalTransferItem.Kind, name: String)

        var outgoingID: UUID? {
            switch self {
            case .text(let id), .file(let id), .preview(let id): id
            default: nil
            }
        }
    }

    enum Status: Int, Error, Sendable {
        case ok = 200
        case created = 201
        case badRequest = 400
        case forbidden = 403
        case notFound = 404
        case conflict = 409
        case tooLarge = 413
        case unsupportedMedia = 415
        case busy = 429
        case unavailable = 503

        var reason: String {
            switch self {
            case .ok: "OK"
            case .created: "Created"
            case .badRequest: "Bad Request"
            case .forbidden: "Forbidden"
            case .notFound: "Not Found"
            case .conflict: "Conflict"
            case .tooLarge: "Payload Too Large"
            case .unsupportedMedia: "Unsupported Media Type"
            case .busy: "Too Many Requests"
            case .unavailable: "Service Unavailable"
            }
        }
    }

    struct Request: Sendable {
        let route: Route
        let length: Int

        init(header: Data, host: String, token: String) throws(Status) {
            guard header.count <= LocalTransferHTTP.headerLimit,
                header.allSatisfy({ $0 == 9 || $0 == 10 || $0 == 13 || (32...126).contains($0) }),
                let header = String(data: header, encoding: .ascii)
            else { throw .badRequest }
            let lines = header.components(separatedBy: "\r\n")
            guard let first = lines.first else { throw .badRequest }
            let request = first.split(separator: " ", omittingEmptySubsequences: false)
            guard request.count == 3, request[2] == "HTTP/1.1" else { throw .badRequest }
            let fields = try Self.fields(from: lines.dropFirst())
            guard fields["host"] == host else { throw .forbidden }
            guard fields["transfer-encoding"] == nil, fields["expect"] == nil else { throw .badRequest }
            let prefix = "/" + token + "/"
            guard request[1].hasPrefix(prefix) else { throw .notFound }
            let path = String(request[1].dropFirst(prefix.count))
            let site = fields["sec-fetch-site"]
            guard site == nil || site == "same-origin" || site == "none" else { throw .forbidden }
            let origin = "http://" + host
            if let sentOrigin = fields["origin"], sentOrigin != origin { throw .forbidden }

            switch request[0] {
            case "GET":
                guard fields["content-length"] == nil || fields["content-length"] == "0" else { throw .badRequest }
                length = 0
                route = try Self.readRoute(path, fields: fields)
            case "POST":
                guard fields["origin"] == origin, fields[LocalTransferHTTP.requestHeader] == "1" else {
                    throw .forbidden
                }
                guard let rawLength = fields["content-length"], !rawLength.isEmpty,
                    rawLength.utf8.allSatisfy({ (48...57).contains($0) }), let size = Int(rawLength)
                else { throw .badRequest }
                length = size
                route = try Self.uploadRoute(path, size: size, fields: fields)
            default:
                throw .notFound
            }
        }

        private static func fields(from lines: ArraySlice<String>) throws(Status) -> [String: String] {
            var fields: [String: String] = [:]
            for line in lines {
                guard let colon = line.firstIndex(of: ":") else { throw .badRequest }
                let name = line[..<colon].lowercased()
                guard !name.isEmpty, name.utf8.allSatisfy({
                    (97...122).contains($0) || (48...57).contains($0) || $0 == 45
                }), fields[name] == nil else { throw .badRequest }
                let value = line[line.index(after: colon)...]
                guard !value.contains("\r"), !value.contains("\n") else { throw .badRequest }
                fields[name] = value.trimmingCharacters(in: .init(charactersIn: " \t"))
            }
            return fields
        }

        private static func readRoute(_ path: String, fields: [String: String]) throws(Status) -> Route {
            if path.isEmpty { return .page }
            if path == "items" {
                guard fields[LocalTransferHTTP.requestHeader] == "1" else { throw .forbidden }
                return .items
            }
            let parts = path.split(separator: "/", omittingEmptySubsequences: false)
            guard parts.count == 2, let id = UUID(uuidString: String(parts[1])) else { throw .notFound }
            switch parts[0] {
            case "text":
                guard fields[LocalTransferHTTP.requestHeader] == "1" else { throw .forbidden }
                return .text(id)
            case "file": return .file(id)
            case "preview": return .preview(id)
            default: throw .notFound
            }
        }

        private static func uploadRoute(
            _ path: String, size: Int, fields: [String: String]
        ) throws(Status) -> Route {
            guard fields["content-type"] == "application/octet-stream" else { throw .unsupportedMedia }
            switch path {
            case "send-text":
                guard size <= LocalTransferItem.textLimit else { throw .tooLarge }
                guard size > 0 else { throw .badRequest }
                return .upload(.text, name: "")
            case "send-file":
                guard size <= LocalTransferItem.fileLimit else { throw .tooLarge }
                guard let rawName = fields["x-tinycast-filename"], rawName.utf8.count <= 540,
                    let name = rawName.removingPercentEncoding, LocalTransferItem.validFileName(name)
                else { throw .badRequest }
                return .upload(.file, name: name)
            default: throw .notFound
            }
        }
    }

    struct Response: Sendable {
        var status: Status = .ok
        var type = "text/plain; charset=utf-8"
        var body = Data()
        var disposition: String?
        var nonce: String?

        var header: Data {
            let policy = if let nonce {
                "default-src 'none'; script-src 'nonce-\(nonce)'; style-src 'nonce-\(nonce)'; "
                    + "img-src 'self' blob:; connect-src 'self'; form-action 'none'; base-uri 'none'; frame-ancestors 'none'"
            } else { "default-src 'none'; frame-ancestors 'none'" }
            var headers = [
                "HTTP/1.1 \(status.rawValue) \(status.reason)",
                "Content-Type: \(type)", "Content-Length: \(body.count)", "Connection: close",
                "Cache-Control: no-store", "Referrer-Policy: no-referrer", "X-Content-Type-Options: nosniff",
                "Cross-Origin-Resource-Policy: same-origin", "X-Frame-Options: DENY", "Content-Security-Policy: \(policy)"
            ]
            if let disposition { headers.append("Content-Disposition: \(disposition)") }
            return Data((headers.joined(separator: "\r\n") + "\r\n\r\n").utf8)
        }

        static func download(_ item: LocalTransferItem) -> Self {
            let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._")
            let name = item.name.addingPercentEncoding(withAllowedCharacters: allowed) ?? "Download"
            return Self(type: "application/octet-stream", body: item.data,
                        disposition: "attachment; filename=\"Download\"; filename*=UTF-8''\(name)")
        }
    }
}
