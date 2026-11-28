import Foundation
import KeymapCore

let usage = """
    keymap \(Version.string) — lightweight keyboard remapping for macOS

    USAGE: keymap <command>

    COMMANDS:
      run         Run in the foreground (Ctrl-C to stop and restore the keyboard)
      install     Install a LaunchAgent that runs keymap at login, and start it
      uninstall   Stop and remove the LaunchAgent, restoring the keyboard
      restart     Restart the LaunchAgent
      status      Show whether keymap is running and which rules are active
      version     Print the version

    Rules are compiled in; edit Sources/KeymapCore/DefaultConfig.swift and rebuild.
    """

let config = Config.default

func requireValidConfig() {
    let errors = config.validationErrors()
    guard !errors.isEmpty else { return }
    errors.forEach { Log.error("invalid configuration: \($0)") }
    exit(ExitCode.config)
}

func install() {
    requireValidConfig()
    let executable = currentExecutablePath
    if executable.contains("/.build/") {
        fail("""
            refusing to install a binary from a build directory (\(executable)); \
            it would break on the next clean build. Run `make install` instead.
            """, code: ExitCode.usage)
    }
    Accessibility.forgetPrompt()
    do {
        try LaunchAgent.install(executable: executable)
    } catch {
        fail("\(error)")
    }
    let signature = CodeSignature.of(path: executable)
    print("""
        Installed and started \(LaunchAgent.label)
          binary:    \(executable)
          signature: \(signature.summary)
          log:       \(LaunchAgent.logURL.path)

        If prompted, allow keymap in System Settings → Privacy & Security → Accessibility.
        keymap starts working within about 15 seconds of the permission being granted.
        """)
    if !signature.keepsPermissionAcrossRebuilds {
        print("""

            Note: this binary is not signed with a certificate, so macOS forgets the
            Accessibility permission whenever it is replaced. After every rebuild, remove
            the old keymap entry from the Accessibility list and enable it again — or set
            SIGN_IDENTITY in config.mk (see README) to avoid this.
            """)
    }
}

@MainActor func uninstall() {
    do {
        try LaunchAgent.uninstall()
    } catch {
        fail("\(error)")
    }
    // The agent removes the mapping when it stops, but not if it had crashed.
    HIDKeyMapping(remaps: config.hidRemaps).remove()
    print("Uninstalled \(LaunchAgent.label) and restored the keyboard.")
}

func restart() {
    guard LaunchAgent.isInstalled else { fail("not installed; run `keymap install` first", code: ExitCode.usage) }
    guard LaunchAgent.restart() else { fail("launchctl kickstart failed") }
    print("Restarted \(LaunchAgent.label).")
}

@MainActor func status() {
    let agent = LaunchAgent.status()
    let agentLine: String
    if let pid = agent.pid {
        agentLine = "running (pid \(pid))"
    } else if agent.isLoaded {
        agentLine = "installed, not running" + (agent.lastExitStatus.map { " (last exit \($0))" } ?? "")
    } else {
        agentLine = "not installed"
    }
    let isApplied = HIDKeyMapping(remaps: config.hidRemaps).isApplied
    // Report on the binary the agent runs, which may differ from this one.
    let binary = LaunchAgent.installedExecutable ?? currentExecutablePath

    print("""
        keymap \(Version.string)
          agent:        \(agentLine)
          HID mapping:  \(isApplied ? "applied" : "not applied")
          signature:    \(CodeSignature.of(path: binary).summary)
          log:          \(LaunchAgent.logURL.path)

        rules:
        """)
    config.summary.forEach { print("  \($0)") }
    if agent.pid != nil && !isApplied {
        print("\nkeymap is running but not active yet — most likely waiting for the Accessibility permission.")
    }
}

switch CommandLine.arguments.dropFirst().first {
case "run":
    requireValidConfig()
    let daemon = Daemon(config: config)
    daemon.run()
case "install":
    install()
case "uninstall":
    uninstall()
case "restart":
    restart()
case "status":
    status()
case "version", "--version", "-v":
    print(Version.string)
case nil, "help", "--help", "-h":
    print(usage)
case let command?:
    Log.error("unknown command '\(command)'\n")
    print(usage)
    exit(ExitCode.usage)
}
