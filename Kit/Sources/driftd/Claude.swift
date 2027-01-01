import Foundation

/// Runs the `claude` command on this server, with no tools, settings, memory or saved session.
enum Claude {
    struct Unavailable: LocalizedError { let errorDescription: String? }

    private static var binary: String {
        if let chosen = ProcessInfo.processInfo.environment["DRIFT_CLAUDE"] { return chosen }
        let places = [URL.homeDirectory.path + "/.local/bin/claude", "/usr/local/bin/claude", "/usr/bin/claude", "/opt/homebrew/bin/claude"]
        return places.first(where: FileManager.default.isExecutableFile) ?? places[0]
    }

    static func ask(_ prompt: String, system: String, model: String, schema: String? = nil, folder: URL) async throws -> Data {
        var arguments = ["-p", "--output-format", "json", "--model", model, "--no-session-persistence", "--setting-sources", "",
                         "--strict-mcp-config", "--tools", "", "--system-prompt", system]
        if let schema { arguments += ["--json-schema", schema] }
        let output = try await run(arguments, input: prompt, folder: folder)
        guard let result = try? JSONSerialization.jsonObject(with: output) as? [String: Any] else {
            throw Unavailable(errorDescription: "Claude didn’t answer on your server.")
        }
        if result["is_error"] as? Bool == true {
            throw Unavailable(errorDescription: "Claude on your server: \((result["result"] as? String ?? "unknown error").prefix(160))")
        }
        if schema != nil {
            guard let structured = result["structured_output"] else { throw CocoaError(.coderReadCorrupt) }
            return try JSONSerialization.data(withJSONObject: structured)
        }
        return Data((result["result"] as? String ?? "").utf8)
    }

    private static func run(_ arguments: [String], input: String, folder: URL) async throws -> Data {
        let process = Process()
        process.executableURL = URL(filePath: binary)
        process.arguments = arguments
        process.currentDirectoryURL = folder
        // A plain environment, so a service started from an agent session doesn’t inherit that session.
        let inherited = ProcessInfo.processInfo.environment
        var environment = ["PATH": "\(URL.homeDirectory.path)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"]
        for name in ["HOME", "USER", "LOGNAME", "TMPDIR", "LANG", "CLAUDE_CODE_OAUTH_TOKEN"] { environment[name] = inherited[name] }
        process.environment = environment
        let stdin = Pipe(), stdout = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        do { try process.run() }
        catch { throw Unavailable(errorDescription: "Claude isn’t installed where Drift looks for it on your server.") }
        try? stdin.fileHandleForWriting.write(contentsOf: Data(input.utf8))
        try? stdin.fileHandleForWriting.close()
        let timer = Task {
            try await Task.sleep(for: .seconds(90))
            process.terminate()
        }
        defer { timer.cancel() }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                let data = (try? stdout.fileHandleForReading.readToEnd()) ?? Data()
                process.waitUntilExit()
                continuation.resume(returning: data)
            }
        }
    }
}
