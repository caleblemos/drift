import DriftKit
import Foundation
import SQLite3

// The only part of Drift that needs Full Disk Access, so it does one thing: copies app sessions from Apple's files into Drift's
// own database, then quits. launchd runs it every five minutes. It opens no connection and starts no other program.

let environment = ProcessInfo.processInfo.environment
let folder = environment["DRIFT_HOME"].map { URL(filePath: $0) } ?? URL.applicationSupportDirectory.appending(path: "Drift")
let library = environment["DRIFT_LIBRARY"].map { URL(filePath: $0) } ?? URL.libraryDirectory
let stream = library.appending(path: "Biome/streams/restricted/App.InFocus")
let store = try Store(url: folder.appending(path: "drift.sqlite3"))

/// The iPhones and iPads that share with this Mac, by folder name. Other devices, such as an Apple TV, are left out.
func peers() -> [String: AppUse.Device]? {
    var db: OpaquePointer?, row: OpaquePointer?
    defer { sqlite3_finalize(row); sqlite3_close(db) }
    // Immutable, so nothing beside Apple's database is touched.
    let address = library.appending(path: "Biome/sync/sync.db").absoluteString + "?mode=ro&immutable=1"
    guard sqlite3_open_v2(address, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK,
          sqlite3_prepare_v2(db, "SELECT device_identifier, COALESCE(name, '') FROM DevicePeer WHERE platform = 2", -1, &row, nil) == SQLITE_OK else { return nil }
    var found = [String: AppUse.Device]()
    while sqlite3_step(row) == SQLITE_ROW {
        guard let id = sqlite3_column_text(row, 0), let name = sqlite3_column_text(row, 1) else { continue }
        found[String(cString: id)] = String(cString: name).localizedCaseInsensitiveContains("ipad") ? .pad : .phone
    }
    return found
}

func sessions(_ folder: URL, _ device: AppUse.Device) -> [AppUse] {
    let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
        .compactMap { file in Int(file.lastPathComponent).map { ($0, file) } }.sorted { $0.0 < $1.0 }
    return ScreenTimeFiles.sessions(in: files.compactMap { try? Data(contentsOf: $0.1, options: .mappedIfSafe) }, device: device)
}

var state = ScreenTimeStatus.State.empty
do {
    _ = try FileManager.default.contentsOfDirectory(at: stream, includingPropertiesForKeys: nil)
    let known = peers()
    for shared in (try? FileManager.default.contentsOfDirectory(at: stream.appending(path: "remote"), includingPropertiesForKeys: nil)) ?? [] {
        guard let device = known == nil ? .phone : known?[shared.lastPathComponent] else { continue }
        let found = sessions(shared, device)
        try store.save(found)
        if !found.isEmpty { state = .ready }
    }
    try store.save(sessions(stream.appending(path: "local"), .mac))
} catch let error as CocoaError where error.code == .fileReadNoPermission {
    state = .denied
} catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
    state = .empty
}
try store.set("screenTime", ScreenTimeStatus(state: state))
print(state.rawValue)
