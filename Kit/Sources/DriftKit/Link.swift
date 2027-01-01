import Foundation
#if canImport(Network)
import Network
import Security
#endif

/// Where the server is and the key both sides hold. It travels once, inside a `drift://pair` link.
public struct Pairing: Codable, Hashable, Sendable {
    public var key: Data
    /// Tried in order.
    public var hosts: [String]
    public var port: UInt16
    public static let port: UInt16 = 4747

    public init(key: Data, hosts: [String], port: UInt16 = Pairing.port) {
        self.key = key
        self.hosts = hosts
        self.port = port
    }

    public static func newKey() -> Data {
        // The system's own generator, made for keys on Apple's systems and on Linux.
        var dice = SystemRandomNumberGenerator()
        return Data((0..<32).map { _ in UInt8.random(in: .min ... .max, using: &dice) })
    }

    public var url: URL {
        var parts = URLComponents()
        parts.scheme = "drift"
        parts.host = "pair"
        let safe = key.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        parts.queryItems = [URLQueryItem(name: "key", value: safe), URLQueryItem(name: "port", value: String(port))]
            + hosts.map { URLQueryItem(name: "host", value: $0) }
        return parts.url!
    }

    public init?(url: URL) {
        guard url.scheme == "drift", url.host() == "pair",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              var text = items.first(where: { $0.name == "key" })?.value else { return nil }
        text = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while text.count % 4 != 0 { text += "=" }
        let hosts = items.filter { $0.name == "host" }.compactMap(\.value).filter { !$0.isEmpty }
        guard let key = Data(base64Encoded: text), key.count == 32, !hosts.isEmpty else { return nil }
        self.init(key: key, hosts: hosts, port: items.first { $0.name == "port" }?.value.flatMap(UInt16.init) ?? Self.port)
    }
}

public struct Request: Codable, Sendable {
    public var push: [Entry]
    /// The last revision seen from `server`.
    public var since: Int
    public var server: String?
    public var profile: Profile
    public var review: ReviewScope?
    /// Where the phone is. The server's own clock means nothing to a day that starts at 4 AM.
    public var timeZone = TimeZone.current.identifier

    public init(push: [Entry] = [], since: Int = 0, server: String? = nil, profile: Profile, review: ReviewScope? = nil) {
        self.push = push
        self.since = since
        self.server = server
        self.profile = profile
        self.review = review
    }
}

public struct Reply: Codable, Sendable {
    public var server: String
    public var name: String
    public var rev: Int
    public var entries: [Entry]
    public var more: Bool
    /// Entries still being sorted.
    public var waiting: Int
    /// Why sorting is stuck, in words for the person.
    public var trouble: String?
    public var review: Review?

    public init(server: String, name: String, rev: Int, entries: [Entry], more: Bool, waiting: Int, trouble: String? = nil, review: Review? = nil) {
        self.server = server
        self.name = name
        self.rev = rev
        self.entries = entries
        self.more = more
        self.waiting = waiting
        self.trouble = trouble
        self.review = review
    }
}

public struct LinkError: LocalizedError, Equatable {
    public let errorDescription: String?
    public init(_ words: String) { errorDescription = words }
}

/// One request and one reply over TLS with a shared key: a caller without the key can't finish the handshake, and
/// neither side needs a certificate. Each message is a 4-byte length and JSON.
public enum Link {
    static let limit = 8 << 20

    public static func framed(_ body: Data) -> Data { withUnsafeBytes(of: UInt32(body.count).bigEndian) { Data($0) } + body }

    /// What the 4 bytes in front say is coming, if that is a sane amount.
    public static func length(_ head: Data) -> Int? {
        let count = head.reduce(0) { $0 << 8 | Int($1) }
        return count > 0 && count <= limit ? count : nil
    }
}

#if canImport(Network)
public extension Link {
    private static let queue = DispatchQueue(label: "drift.link", attributes: .concurrent)

    private static func parameters(_ key: Data) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let options = tls.securityProtocolOptions
        let secret = key.withUnsafeBytes { DispatchData(bytes: $0) }
        let identity = Data("drift".utf8).withUnsafeBytes { DispatchData(bytes: $0) }
        sec_protocol_options_add_pre_shared_key(options, secret as __DispatchData, identity as __DispatchData)
        sec_protocol_options_append_tls_ciphersuite(options, tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256))!)
        sec_protocol_options_set_min_tls_protocol_version(options, .TLSv12)
        sec_protocol_options_set_max_tls_protocol_version(options, .TLSv12)
        let tcp = NWProtocolTCP.Options()
        tcp.connectionTimeout = 5
        tcp.noDelay = true
        return NWParameters(tls: tls, tcp: tcp)
    }

    static func send(_ request: Request, to pairing: Pairing, timeout: TimeInterval = 12) async throws -> Reply {
        let body = try JSONEncoder().encode(request)
        for host in pairing.hosts {
            guard let port = NWEndpoint.Port(rawValue: pairing.port) else { break }
            let connection = NWConnection(host: NWEndpoint.Host(host), port: port, using: parameters(pairing.key))
            guard (try? await open(connection, timeout: 5)) != nil else { continue }
            defer { connection.cancel() }
            let data = try await within(timeout, connection) {
                try await write(body, to: connection)
                return try await read(from: connection)
            }
            return try JSONDecoder().decode(Reply.self, from: data)
        }
        try Task.checkCancellation()
        throw LinkError("Can’t reach your server right now.")
    }

    /// Listens until the process ends, for tests and the simulator. `answer` runs once per connection.
    static func listen(key: Data, port: UInt16, answer: @escaping @Sendable (Request) async throws -> Reply) throws -> NWListener {
        let parameters = parameters(key)
        parameters.allowLocalEndpointReuse = true
        let listener = try NWListener(using: parameters, on: NWEndpoint.Port(rawValue: port)!)
        listener.newConnectionLimit = NWListener.InfiniteConnectionLimit
        listener.newConnectionHandler = { connection in
            Task {
                do {
                    try await open(connection, timeout: 5)
                    let data = try await within(15, connection) { try await read(from: connection) }
                    let reply = try await answer(JSONDecoder().decode(Request.self, from: data))
                    let body = try JSONEncoder().encode(reply)
                    try await within(15, connection) {
                        try await write(body, to: connection)
                        // The caller hangs up once it has the reply.
                        _ = try? await receive(1, from: connection)
                    }
                } catch {}
                connection.cancel()
            }
        }
        listener.start(queue: queue)
        return listener
    }

    // MARK: Pieces

    /// Resumes a continuation once, whichever of several callbacks comes first.
    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var waiting: CheckedContinuation<Void, Error>?
        init(_ waiting: CheckedContinuation<Void, Error>) { self.waiting = waiting }
        func finish(_ result: Result<Void, Error>) {
            lock.lock()
            let continuation = waiting
            waiting = nil
            lock.unlock()
            continuation?.resume(with: result)
        }
    }

    private static func open(_ connection: NWConnection, timeout: TimeInterval) async throws {
        do {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let once = Once(continuation)
                connection.stateUpdateHandler = { state in
                    switch state {
                    case .ready: once.finish(.success(()))
                    case let .failed(error): once.finish(.failure(error))
                    case .cancelled: once.finish(.failure(CancellationError()))
                    default: break
                    }
                }
                connection.start(queue: queue)
                queue.asyncAfter(deadline: .now() + timeout) { once.finish(.failure(LinkError("Timed out."))) }
            }
        } catch {
            connection.cancel()
            throw error
        }
    }

    /// Cancelling the connection is what ends a stuck read or write.
    private static func within<T: Sendable>(_ seconds: TimeInterval, _ connection: NWConnection,
                                            _ work: @escaping @Sendable () async throws -> T) async throws -> T {
        let timer = Task {
            try await Task.sleep(for: .seconds(seconds))
            connection.cancel()
        }
        defer { timer.cancel() }
        return try await withTaskCancellationHandler { try await work() } onCancel: { connection.cancel() }
    }

    private static func write(_ body: Data, to connection: NWConnection) async throws {
        guard body.count <= limit else { throw LinkError("Too much to send at once.") }
        let message = framed(body)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: message, completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            })
        }
    }

    private static func read(from connection: NWConnection) async throws -> Data {
        guard let count = length(try await receive(4, from: connection)) else { throw LinkError("Unexpected message.") }
        return try await receive(count, from: connection)
    }

    private static func receive(_ count: Int, from connection: NWConnection) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: count, maximumLength: count) { data, _, _, error in
                if let data, data.count == count { continuation.resume(returning: data) }
                else { continuation.resume(throwing: error ?? LinkError("The connection closed early.")) }
            }
        }
    }
}
#endif
