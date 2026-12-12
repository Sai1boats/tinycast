import Darwin
import Foundation

enum PortScanner {
    enum Failure: Error {
        case unavailable, changed, denied
    }

    @concurrent static func scan() async throws -> [LocalListener] {
        let count = Int(proc_listallpids(nil, 0))
        guard count > 0 else { throw Failure.unavailable }
        var pids = [pid_t](repeating: 0, count: count + 128)
        let used = pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
        guard used > 0 else { throw Failure.unavailable }
        var result: [LocalListener] = []
        for pid in pids.prefix(Int(used)) where pid > 1 {
            try Task.checkCancellation()
            result.append(contentsOf: listeners(for: pid))
        }
        return result.sorted { ($0.id.port, $0.id.pid) < ($1.id.port, $1.id.pid) }
    }

    @concurrent static func requestStop(_ item: LocalListener) async throws {
        try Task.checkCancellation()
        guard item.canStop(user: getuid(), caller: getpid()) else { throw Failure.denied }
        guard listeners(for: item.id.pid).contains(where: item.stillMatches) else { throw Failure.changed }
        try Task.checkCancellation()
        guard Darwin.kill(item.id.pid, SIGTERM) == 0 else { throw Failure.denied }
    }

    private static func listeners(for pid: pid_t) -> [LocalListener] {
        guard let process = identity(pid) else { return [] }
        let bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard bytes > 0 else { return [] }
        let stride = MemoryLayout<proc_fdinfo>.stride
        var files = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(bytes) / stride + 16)
        let used = files.withUnsafeMutableBytes {
            proc_pidinfo(pid, PROC_PIDLISTFDS, 0, $0.baseAddress, Int32($0.count))
        }
        guard used > 0 else { return [] }
        var ports: [UInt16: Set<String>] = [:]
        for file in files.prefix(Int(used) / stride) where file.proc_fdtype == PROX_FDTYPE_SOCKET {
            var socket = socket_fdinfo()
            let size = Int32(MemoryLayout<socket_fdinfo>.size)
            guard proc_pidfdinfo(pid, file.proc_fd, PROC_PIDFDSOCKETINFO, &socket, size) == size,
                socket.psi.soi_kind == SOCKINFO_TCP,
                socket.psi.soi_proto.pri_tcp.tcpsi_state == TSI_S_LISTEN
            else { continue }
            let raw = socket.psi.soi_proto.pri_tcp.tcpsi_ini.insi_lport
            let port = UInt16(bigEndian: UInt16(truncatingIfNeeded: raw))
            if port > 0 { ports[port, default: []].insert(socket.psi.soi_family == AF_INET6 ? "IPv6" : "IPv4") }
        }
        guard !ports.isEmpty else { return [] }
        var path = [UInt8](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let length = path.withUnsafeMutableBytes { proc_pidpath(pid, $0.baseAddress, UInt32($0.count)) }
        guard length > 0, let verified = identity(pid), verified == process else { return [] }
        guard let executable = String(bytes: path.prefix { $0 != 0 }, encoding: .utf8) else { return [] }
        let directory = workingDirectory(pid)
        return ports.map { port, families in
            LocalListener(
                id: .init(pid: pid, started: process.started, port: port), executable: executable,
                directory: directory, owner: process.owner, families: families)
        }
    }

    private static func identity(_ pid: pid_t) -> (started: UInt64, owner: UInt32)? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return (info.pbi_start_tvsec * 1_000_000 + info.pbi_start_tvusec, info.pbi_uid)
    }

    private static func workingDirectory(_ pid: pid_t) -> String {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return "" }
        return withUnsafeBytes(of: info.pvi_cdir.vip_path) {
            String(bytes: $0.prefix { $0 != 0 }, encoding: .utf8) ?? ""
        }
    }
}
