import Foundation

struct LocalTransferItem: Identifiable, Sendable {
    enum Kind: String, Encodable, Sendable {
        case text
        case file
    }

    static let fileLimit = 32 * 1024 * 1024
    static let textLimit = 64 * 1024
    static let queueLimit = 64 * 1024 * 1024
    static let itemLimit = 8

    let id = UUID()
    let kind: Kind
    let name: String
    let data: Data
    let previewPNG: Data?

    init(kind: Kind, name: String, data: Data, previewPNG: Data? = nil) {
        self.kind = kind
        self.name = name
        self.data = data
        self.previewPNG = previewPNG
    }

    var text: String {
        String(bytes: data, encoding: .utf8) ?? ""
    }

    static func validFileName(_ name: String) -> Bool {
        let invalid = CharacterSet(charactersIn: "/\\:").union(.controlCharacters)
        return !name.isEmpty && !name.hasPrefix(".") && name.utf8.count <= 180
            && name.rangeOfCharacter(from: invalid) == nil
            && !name.unicodeScalars.contains {
                (0x202A...0x202E).contains($0.value) || (0x2066...0x2069).contains($0.value)
            }
    }
}
