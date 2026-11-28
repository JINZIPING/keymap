import Foundation

enum Version {
    static let string = "0.1.0"
}

enum Log {
    static func info(_ message: String) { write("info", message) }
    static func warn(_ message: String) { write("warn", message) }
    static func error(_ message: String) { write("error", message) }

    private static func write(_ level: String, _ message: String) {
        let line = "\(Date().formatted(.iso8601)) [\(level)] \(message)\n"
        FileHandle.standardError.write(Data(line.utf8))
    }
}

/// Runs a command to completion and captures its combined output.
func runProcess(_ path: String, _ arguments: [String]) -> (status: Int32, output: String) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    do {
        try process.run()
    } catch {
        return (-1, "\(error)")
    }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (process.terminationStatus, String(decoding: data, as: UTF8.self))
}

var currentExecutablePath: String {
    let path = Bundle.main.executablePath ?? CommandLine.arguments[0]
    return URL(fileURLWithPath: path).resolvingSymlinksInPath().path
}

func homeURL(_ relativePath: String) -> URL {
    FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(relativePath)
}

/// A file in keymap's cache directory, which is created if needed.
func cacheURL(_ name: String) -> URL {
    let directory = homeURL("Library/Caches/keymap")
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory.appendingPathComponent(name)
}

func fail(_ message: String, code: Int32 = ExitCode.software) -> Never {
    Log.error(message)
    exit(code)
}

/// `sysexits.h` codes, so launchd and shell scripts get meaningful statuses.
enum ExitCode {
    static let ok: Int32 = 0
    static let usage: Int32 = 64
    static let software: Int32 = 70
    static let tempFail: Int32 = 75
    static let config: Int32 = 78
}
