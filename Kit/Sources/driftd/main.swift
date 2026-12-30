import CoreImage
import CoreImage.CIFilterBuiltins
import DriftKit
import Foundation

let folder = ProcessInfo.processInfo.environment["DRIFT_HOME"].map { URL(filePath: $0) }
    ?? URL.applicationSupportDirectory.appending(path: "Drift")
let port = ProcessInfo.processInfo.environment["DRIFT_PORT"].flatMap(UInt16.init) ?? Pairing.port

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

func output(_ path: String, _ arguments: [String]) -> String {
    let process = Process(), pipe = Pipe()
    process.executableURL = URL(filePath: path)
    process.arguments = arguments
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    guard (try? process.run()) != nil else { return "" }
    let data = (try? pipe.fileHandleForReading.readToEnd()) ?? Data()
    process.waitUntilExit()
    return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
}

/// This Mac's names, home network first. The Tailscale name works from anywhere once Tailscale is on at both ends.
func hosts() -> [String] {
    var found = [output("/usr/sbin/scutil", ["--get", "LocalHostName"]) + ".local"]
    let tailscale = ["/usr/local/bin/tailscale", "/opt/homebrew/bin/tailscale", "/Applications/Tailscale.app/Contents/MacOS/Tailscale"]
        .first(where: FileManager.default.isExecutableFile) ?? ""
    if let status = try? JSONSerialization.jsonObject(with: Data(output(tailscale, ["status", "--json"]).utf8)) as? [String: Any],
       let node = status["Self"] as? [String: Any] {
        found += (node["TailscaleIPs"] as? [String] ?? []).filter { $0.contains(".") }
    }
    return found
}

switch CommandLine.arguments.dropFirst().first ?? "help" {
case "serve":
    let service = try Service(folder: folder)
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
    await service.wake()
    while true { try await Task.sleep(for: .seconds(3600)) }

case "pair":
    let pairing = Pairing(key: try key(), hosts: hosts(), port: port)
    if CommandLine.arguments.contains("--link") { print(pairing.url.absoluteString); break }
    let code = CIFilter.qrCodeGenerator()
    code.message = Data(pairing.url.absoluteString.utf8)
    let file = FileManager.default.temporaryDirectory.appending(path: "drift-pair.png")
    guard let image = code.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)) else { exit(1) }
    try CIContext().writePNGRepresentation(of: image, to: file, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    print("Point the iPhone camera at the code and open it in Drift.")
    _ = output("/usr/bin/open", [file.path])

case "report":
    let store = try Store(url: folder.appending(path: "drift.sqlite3"))
    let argument = CommandLine.arguments.dropFirst(2).first
    if argument == "week" {
        let days = Day(containing: .now).trailing(7)
        let entries = try store.entries(from: days[0].start, to: days[6].end)
        print(Review.facts(Report(entries: entries, days: days, profile: store.fact("profile") ?? Profile()), entries: entries))
    } else {
        print(try Service.page(argument.flatMap { Day(key: $0) } ?? Day(containing: .now), store: store))
    }

case "screentime":
    let store = try Store(url: folder.appending(path: "drift.sqlite3"))
    let status: ScreenTimeStatus? = store.fact("screenTime")
    let recent = try store.uses(from: .now.addingTimeInterval(-40 * 86400), to: .distantFuture)
    let phone = recent.filter { $0.device != .mac }
    switch status?.state {
    case .ready:
        let since = phone.first?.start.formatted(date: .abbreviated, time: .omitted) ?? "–", last = phone.last?.end.formatted(date: .abbreviated, time: .shortened) ?? "–"
        print("On. \(phone.count) app sessions from your phone since \(since), the latest at \(last).")
    case .empty:
        print("""
            Your Mac lets Drift in, but no iPhone shares its Screen Time with it.
            Turn on Share Across Devices under Settings > Screen Time, on the iPhone and on this Mac. It can take a while to arrive.
            """)
    default:
        print("""
            Screen Time is off. macOS needs your OK first:
              1. In the window that opens, press + and choose drift-screentime, or drag it in from Finder.
              2. Make sure its switch is on. Drift looks again every five minutes, or run: launchctl kickstart gui/$UID/io.github.caleblemos.drift-screentime
            Only that small program gets access. It reads the app history, never connects to anything, and quits.
            """)
        if !CommandLine.arguments.contains("--quiet") {
            _ = output("/usr/bin/open", ["-R", folder.appending(path: "bin/drift-screentime").path])
            _ = output("/usr/bin/open", ["x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"])
        }
    }

default:
    print("""
        driftd serve               sort entries from the phone
        driftd pair [--link]       show the pairing code
        driftd screentime          turn on Screen Time, or see how it is doing
        driftd report [week|DAY]   print today, the last 7 days or one day such as 2026-12-29
        """)
}
