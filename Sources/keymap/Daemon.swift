import ApplicationServices
import Foundation
import KeymapCore

/// `keymap run`: installs the event tap and HID mapping, then services the run loop
/// until terminated. On SIGINT/SIGTERM/SIGHUP the HID mapping is removed again. (A
/// crash or SIGKILL leaves it in place; `keymap uninstall` removes it.)
@MainActor
final class Daemon {
    private let config: Config
    private let hidMapping: HIDKeyMapping
    private let remapper: Remapper
    private var deviceMonitor: DeviceMonitor?
    private var signalSources: [DispatchSourceSignal] = []
    private var permissionTimer: Timer?

    init(config: Config) {
        self.config = config
        hidMapping = HIDKeyMapping(remaps: config.hidRemaps)
        remapper = Remapper(config: config)
    }

    func run() -> Never {
        SingleInstance.acquire()
        installSignalHandlers()
        if !start() { waitForAccessibility() }
        RunLoop.main.run()
        exit(ExitCode.ok)
    }

    private func start() -> Bool {
        guard remapper.start() else { return false }
        hidMapping.apply()
        let monitor = DeviceMonitor { [hidMapping] reason in
            Log.info("re-applying key mapping: \(reason)")
            hidMapping.apply()
        }
        monitor.start()
        deviceMonitor = monitor
        Log.info("keymap \(Version.string) running")
        config.summary.forEach { Log.info("  \($0)") }
        return true
    }

    // MARK: - Accessibility permission

    /// The event tap needs the Accessibility permission. Until it is granted, retry
    /// periodically. A running process does not always observe a newly granted
    /// permission, so shortly after the prompt (when the user is likely granting it)
    /// keymap under launchd also exits after a few seconds and lets launchd start a
    /// fresh process, which reliably does. Later it only polls, so an ignored prompt
    /// does not turn into an endless restart loop filling the log.
    private func waitForAccessibility() {
        Accessibility.promptIfAppropriate()
        Log.warn("""
            waiting for Accessibility permission: System Settings → Privacy & Security → \
            Accessibility → enable \(currentExecutablePath)
            """)

        let underLaunchd = Accessibility.isRunningUnderLaunchd
        let restartToRefresh = underLaunchd && Accessibility.promptedWithin(Accessibility.refreshWindow)
        let started = Date()
        var hinted = false
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.start() {
                    self.permissionTimer?.invalidate()
                    self.permissionTimer = nil
                    return
                }
                let waited = Date().timeIntervalSince(started)
                if restartToRefresh && waited > 5 {
                    Log.info("still no Accessibility permission; exiting so launchd restarts keymap")
                    exit(ExitCode.tempFail)
                }
                if !underLaunchd && !hinted && waited > 10 {
                    hinted = true
                    Log.info("if you have already granted the permission, restart `keymap run`")
                }
            }
        }
    }

    // MARK: - Shutdown

    private func installSignalHandlers() {
        for signalNumber in [SIGINT, SIGTERM, SIGHUP] {
            signal(signalNumber, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: signalNumber, queue: .main)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated { self?.shutdown(signal: signalNumber) }
            }
            source.resume()
            signalSources.append(source)
        }
    }

    private func shutdown(signal signalNumber: Int32) {
        Log.info("received signal \(signalNumber); restoring keyboard and exiting")
        // Unconditionally: a previous instance that crashed may have left it applied.
        hidMapping.remove()
        exit(ExitCode.ok)
    }
}

/// Ensures only one `keymap run` is active. Two would each synthesize an Escape per
/// tap, and stopping one would remove the HID mapping from under the other.
enum SingleInstance {
    private static let lockURL = cacheURL("run.lock")

    /// Under launchd, waits for the lock (e.g. while a foreground `keymap run` is
    /// active) instead of exiting into a restart loop. In the foreground, fails fast.
    static func acquire() {
        let fd = open(lockURL.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o644)
        guard fd >= 0 else { fail("cannot open \(lockURL.path): \(String(cString: strerror(errno)))") }

        if flock(fd, LOCK_EX | LOCK_NB) == 0 { return }  // held until the process exits
        guard Accessibility.isRunningUnderLaunchd else {
            fail("another keymap is already running (see `keymap status`); stop it first", code: ExitCode.tempFail)
        }
        Log.info("another keymap is running; waiting for it to exit")
        guard flock(fd, LOCK_EX) == 0 else { fail("cannot lock \(lockURL.path)") }
    }
}

enum Accessibility {
    /// launchd sets `XPC_SERVICE_NAME` to the job label for the processes it starts.
    static var isRunningUnderLaunchd: Bool {
        ProcessInfo.processInfo.environment["XPC_SERVICE_NAME"] == LaunchAgent.label
    }

    /// How long after the prompt keymap keeps restarting to pick up the permission.
    static let refreshWindow: TimeInterval = 10 * 60
    private static let repromptInterval: TimeInterval = 24 * 60 * 60
    private static let promptMarker = cacheURL("accessibility-prompted")

    static func promptedWithin(_ interval: TimeInterval) -> Bool {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: promptMarker.path),
              let prompted = attributes[.modificationDate] as? Date
        else { return false }
        return Date().timeIntervalSince(prompted) < interval
    }

    /// Shows the system "allow keymap to control this computer" prompt. Under launchd
    /// at most once a day, so restarts do not keep popping it up. The marker is only
    /// kept for launchd runs: a foreground prompt is for the terminal app, and must
    /// not suppress the one for the installed binary.
    static func promptIfAppropriate() {
        if isRunningUnderLaunchd {
            guard !promptedWithin(repromptInterval) else { return }
            FileManager.default.createFile(atPath: promptMarker.path, contents: nil)
        }
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    /// A newly installed binary needs its own permission, so it gets a fresh prompt.
    static func forgetPrompt() {
        try? FileManager.default.removeItem(at: promptMarker)
    }
}
