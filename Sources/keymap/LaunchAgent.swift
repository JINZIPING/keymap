import Foundation

/// Manages the per-user LaunchAgent that keeps `keymap run` alive across logins.
enum LaunchAgent {
    /// Also used as the code-signing identifier by the Makefile.
    static let label = "io.github.jinziping.keymap"

    static let plistURL = homeURL("Library/LaunchAgents/\(label).plist")
    static let logURL = homeURL("Library/Logs/keymap.log")

    private static var domain: String { "gui/\(getuid())" }
    private static var service: String { "\(domain)/\(label)" }

    struct Status {
        var isLoaded = false
        var pid: Int?
        var lastExitStatus: Int?
    }

    static func install(executable: String) throws {
        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": [executable, "run"],
            "RunAtLoad": true,
            "KeepAlive": true,
            // Avoid a tight restart loop if something is persistently wrong.
            "ThrottleInterval": 10,
            // Keyboard handling is latency sensitive: opt out of background throttling.
            "ProcessType": "Interactive",
            "StandardOutPath": logURL.path,
            "StandardErrorPath": logURL.path,
        ]

        let fileManager = FileManager.default
        try fileManager.createDirectory(at: plistURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fileManager.createDirectory(at: logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: plistURL, options: .atomic)

        try bootout()
        let result = runProcess("/bin/launchctl", ["bootstrap", domain, plistURL.path])
        guard result.status == 0 else {
            throw CLIError("launchctl bootstrap failed: \(result.output.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
    }

    static func uninstall() throws {
        try bootout()
        try? FileManager.default.removeItem(at: plistURL)
    }

    static func restart() -> Bool {
        runProcess("/bin/launchctl", ["kickstart", "-k", service]).status == 0
    }

    static func status() -> Status {
        let result = runProcess("/bin/launchctl", ["print", service])
        guard result.status == 0 else { return Status() }
        return Status(
            isLoaded: true,
            pid: field("pid", in: result.output),
            lastExitStatus: field("last exit code", in: result.output))
    }

    static var isInstalled: Bool { FileManager.default.fileExists(atPath: plistURL.path) }

    static var installedExecutable: String? {
        guard let data = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let arguments = plist["ProgramArguments"] as? [String]
        else { return nil }
        return arguments.first
    }

    /// Unloads the agent and waits until launchd has torn it down: `bootout` returns
    /// before the job is gone, and an immediate `bootstrap` then fails with an I/O error.
    private static func bootout() throws {
        guard status().isLoaded else { return }
        _ = runProcess("/bin/launchctl", ["bootout", service])
        let deadline = Date().addingTimeInterval(10)
        while status().isLoaded {
            guard Date() < deadline else { throw CLIError("timed out waiting for launchd to unload \(label)") }
            Thread.sleep(forTimeInterval: 0.1)
        }
    }

    /// Extracts the leading integer of `name = <int>[: description]` lines in
    /// `launchctl print` output (e.g. `last exit code = 78: EX_CONFIG`).
    private static func field(_ name: String, in output: String) -> Int? {
        for line in output.split(separator: "\n") {
            let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count == 2, parts[0] == name { return Int(parts[1].prefix { $0.isNumber || $0 == "-" }) }
        }
        return nil
    }
}

struct CLIError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}
