import Foundation

struct LocalListener: Identifiable, Equatable, Sendable {
    struct Identity: Hashable, Sendable {
        let pid: Int32
        let started: UInt64
        let port: UInt16
    }

    let id: Identity
    let executable: String
    let directory: String
    let owner: UInt32
    let families: Set<String>

    var name: String { (executable as NSString).lastPathComponent }

    func matches(_ filter: String) -> Bool {
        filter.isEmpty || String(id.port).contains(filter) || String(id.pid).contains(filter)
            || executable.localizedStandardContains(filter) || directory.localizedStandardContains(filter)
            || families.contains { $0.localizedStandardContains(filter) }
    }

    func canStop(user: UInt32, caller: Int32) -> Bool {
        user != 0 && owner == user && id.pid > 1 && id.pid != caller && !executable.isEmpty
    }

    func stillMatches(_ listener: LocalListener?) -> Bool {
        guard let listener else { return false }
        return id == listener.id && executable == listener.executable && owner == listener.owner
    }
}
