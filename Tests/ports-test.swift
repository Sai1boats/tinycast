import Darwin
import Foundation

@main
struct PortsTest {
    static func main() async throws {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        precondition(fd >= 0)
        defer { close(fd) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = INADDR_LOOPBACK.bigEndian
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        address.sin_len = UInt8(length)
        withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                precondition(bind(fd, $0, length) == 0 && listen(fd, 1) == 0)
                precondition(getsockname(fd, $0, &length) == 0)
            }
        }
        let port = UInt16(bigEndian: address.sin_port)
        let listeners = try await PortScanner.scan()
        guard let item = listeners.first(where: { $0.id.pid == getpid() && $0.id.port == port })
        else { fatalError("Missing local listener") }
        precondition(item.families.contains("IPv4") && item.matches(String(port)))
        precondition(item.matches("PORTS-TEST") && item.matches(String(getpid())))
        precondition(!item.directory.isEmpty && !item.executable.isEmpty)
        precondition(!item.canStop(user: getuid(), caller: getpid()))
        precondition(!item.canStop(user: getuid() + 1, caller: 0))
        precondition(item.stillMatches(item) && !item.stillMatches(nil))
        let replacement = LocalListener(
            id: .init(pid: getpid(), started: item.id.started + 1, port: port), executable: item.executable,
            directory: item.directory, owner: item.owner, families: item.families)
        precondition(!item.stillMatches(replacement))
        do {
            try await PortScanner.requestStop(item)
            fatalError("The app must refuse to stop itself")
        } catch PortScanner.Failure.denied {}
        print("Loopback listener, paths, filters and PID reuse guards passed.")
    }
}
