import Foundation

struct RemoteEventParser {
    struct Event: Equatable {
        let name: String
        let data: String
    }

    private var line: [UInt8] = []
    private var name = ""
    private var data: [String] = []
    private var length = 0

    mutating func consume(_ byte: UInt8) throws -> Event? {
        length += 1
        guard length <= 1_048_576 else { throw CocoaError(.coderInvalidValue) }
        guard byte == 10 else {
            line.append(byte)
            return nil
        }
        if line.last == 13 { line.removeLast() }
        defer { line.removeAll(keepingCapacity: true) }
        if line.isEmpty {
            defer { name = ""; data.removeAll(); length = 0 }
            return data.isEmpty ? nil : Event(name: name, data: data.joined(separator: "\n"))
        }
        guard let text = String(bytes: line, encoding: .utf8) else { throw CocoaError(.coderInvalidValue) }
        let fields = text.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard fields.count == 2 else { return nil }
        let value = String(fields[1].first == " " ? fields[1].dropFirst() : fields[1])
        if fields[0] == "event" { name = value }
        if fields[0] == "data" { data.append(value) }
        return nil
    }
}
