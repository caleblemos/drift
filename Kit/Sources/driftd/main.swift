import DriftKit
import Foundation

let environment = ProcessInfo.processInfo.environment
let folder = environment["DRIFT_HOME"].map { URL(filePath: $0) } ?? URL.homeDirectory.appending(path: "drift")
let port = environment["DRIFT_PORT"].flatMap(UInt16.init) ?? Pairing.port

func key() throws -> Data {
    let file = folder.appending(path: "key")
    if let known = try? Data(contentsOf: file), known.count == 32 { return known }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let fresh = Pairing.newKey()
    guard FileManager.default.createFile(atPath: file.path, contents: fresh, attributes: [.posixPermissions: 0o600]) else {
        throw CocoaError(.fileWriteUnknown)
    }
    return fresh
}

switch CommandLine.arguments.dropFirst().first ?? "help" {
case "serve":
    let service = try Service(folder: folder)
    if let path = environment["DRIFT_SOCKET"] {
        try Door.open(at: path) { try await service.answer($0) }
        log("Listening at \(path)")
    } else {
        #if canImport(Network)
        let listener = try Link.listen(key: key(), port: port) { try await service.answer($0) }
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready: log("Listening on \(port)")
            case let .failed(error):
                log("Stopped: \(error)")
                exit(1)
            default: break
            }
        }
        #else
        log("Set DRIFT_SOCKET to where stunnel should knock.")
        exit(1)
        #endif
    }
    await service.wake()
    while true { try await Task.sleep(for: .seconds(3600)) }

case "pair":
    guard let host = environment["DRIFT_HOST"] else { log("Set DRIFT_HOST to this server’s address."); exit(1) }
    print(Pairing(key: try key(), hosts: [host], port: port).url.absoluteString)

case "lock":
    // The same key the way stunnel reads it.
    print("drift:" + (try key()).map { String(format: "%02x", $0) }.joined())

case "report":
    let store = try Store(url: folder.appending(path: "drift.sqlite3"))
    Service.settle(store)
    let argument = CommandLine.arguments.dropFirst(2).first
    if argument == "week" {
        let days = Day(containing: .now).trailing(7)
        let entries = try store.entries(from: days[0].start, to: days[6].end)
        print(Review.facts(Report(entries: entries, days: days, profile: store.fact("profile") ?? Profile()), entries: entries))
    } else {
        print(try Service.page(argument.flatMap { Day(key: $0) } ?? Day(containing: .now), store: store))
    }

default:
    print("""
        driftd serve               sort entries from the phone
        driftd pair                print the link that pairs a phone
        driftd lock                print the key for stunnel
        driftd report [week|DAY]   print today, the last 7 days or one day such as 2026-12-29
        """)
}
