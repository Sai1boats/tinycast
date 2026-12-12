import Foundation

struct TranslationHistory {
    private(set) var entries: [TranslationResult] = []
    private(set) var index: Int?

    mutating func append(_ result: TranslationResult) {
        entries.removeAll { $0 == result }
        entries.insert(result, at: 0)
        entries = Array(entries.prefix(20))
        index = nil
    }

    func canMove(older: Bool) -> Bool {
        if older { return (index ?? -1) + 1 < entries.count }
        return index != nil
    }

    mutating func move(older: Bool) -> TranslationResult? {
        guard canMove(older: older) else { return nil }
        let next = (index ?? -1) + (older ? 1 : -1)
        index = next >= 0 ? next : nil
        return index.map { entries[$0] }
    }

    mutating func resetPosition() {
        index = nil
    }
}
