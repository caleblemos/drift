import DriftKit
import Foundation
#if canImport(Glibc)
import Glibc
private let stream = Int32(SOCK_STREAM.rawValue)
#else
import Darwin
private let stream = SOCK_STREAM
#endif

/// The server's way in: a Unix socket only Drift's own user can open. stunnel stands in front of it and lets through
/// callers that hold the key. One request and one reply, each a 4-byte length and JSON.
enum Door {
    static func open(at path: String, answer: @escaping @Sendable (Request) async throws -> Reply) throws {
        signal(SIGPIPE, SIG_IGN)
        unlink(path)
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        guard path.utf8.count < MemoryLayout.size(ofValue: address.sun_path) else { throw POSIXError(.ENAMETOOLONG) }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
        let door = socket(AF_UNIX, stream, 0)
        umask(0o177)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(door, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        umask(0o077)
        guard door >= 0, bound == 0, listen(door, 16) == 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        Thread.detachNewThread {
            while true {
                let caller = accept(door, nil, nil)
                guard caller >= 0 else { usleep(100_000); continue }
                var patience = timeval(tv_sec: 15, tv_usec: 0)
                for side in [SO_RCVTIMEO, SO_SNDTIMEO] { setsockopt(caller, SOL_SOCKET, side, &patience, socklen_t(MemoryLayout<timeval>.size)) }
                DispatchQueue.global().async {
                    guard let data = read(from: caller), let request = try? JSONDecoder().decode(Request.self, from: data) else { close(caller); return }
                    Task {
                        defer { close(caller) }
                        do { write(Link.framed(try JSONEncoder().encode(try await answer(request))), to: caller) }
                        catch { log("Couldn’t answer: \(error)") }
                    }
                }
            }
        }
    }

    private static func read(from caller: Int32) -> Data? {
        guard let count = read(4, from: caller).flatMap(Link.length) else { return nil }
        return read(count, from: caller)
    }

    private static func read(_ count: Int, from caller: Int32) -> Data? {
        var data = Data(count: count), have = 0
        while have < count {
            let got = data.withUnsafeMutableBytes { recv(caller, $0.baseAddress! + have, count - have, 0) }
            guard got > 0 else { return nil }
            have += got
        }
        return data
    }

    private static func write(_ data: Data, to caller: Int32) {
        var sent = 0
        while sent < data.count {
            let went = data.withUnsafeBytes { send(caller, $0.baseAddress! + sent, data.count - sent, 0) }
            guard went > 0 else { return }
            sent += went
        }
    }
}
