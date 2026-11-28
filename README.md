# keymap

[English](README.md) | [简体中文](README.zh-CN.md)

A tiny keyboard remapper for macOS. You get one binary with rules written in Swift. It needs no kernel or DriverKit extension, no root, and no GUI.

Default rules:

| Key | Behaviour |
|---|---|
| **Caps Lock** | **Control** when held with another key, **Escape** when tapped alone |
| **Tab + H / J / K / L** | **← ↓ ↑ →**. Modifiers still apply: Tab + Shift + H selects to the left. |
| **Tab** alone | Tab, as usual. Cmd‑Tab, Shift‑Tab and Ctrl‑Tab are untouched. |

The rules apply to every connected keyboard, including ones plugged in later.

## Why

[Karabiner-Elements](https://github.com/pqrs-org/Karabiner-Elements) can do all of this and much more. To get there it installs a virtual HID driver, a root daemon and a settings app. If you only need a few dual-role keys and a layer, keymap uses only public macOS APIs:

- **HID event system `UserKeyMapping`**: the mechanism behind `hidutil`. Caps Lock becomes a real Control key below every app, so even password fields see it.
- **`CGEventTap`**: adds the "tap for Escape" behaviour and the Tab layer on top.

So there is no driver to break on macOS updates, and nothing runs as root.

## Install

Requires macOS 13+ and Xcode or the Command Line Tools (Swift 6).

```bash
git clone https://github.com/JINZIPING/keymap.git
cd keymap
make install
```

`make install` builds a release binary, signs it, and copies it to `~/.local/bin/keymap`. It then registers a LaunchAgent that starts keymap at login and restarts it if it crashes. Set `PREFIX=/usr/local`, on the command line or in `config.mk`, to install elsewhere.

On first start, macOS asks you to allow keymap in **System Settings → Privacy & Security → Accessibility**. keymap starts working within about 15 seconds of the permission being granted.

> **Rebuilding:** by default the binary is ad-hoc signed, and macOS forgets the Accessibility permission each time it is replaced. Then you must remove the old `keymap` entry from the Accessibility list and enable it again. To avoid this, sign with a certificate once; see [Keep the permission across rebuilds](#keep-the-permission-across-rebuilds).

### Keep the permission across rebuilds

macOS remembers an ad-hoc signed binary by its exact hash, but it remembers a certificate-signed binary by its identifier and certificate. Sign with any code-signing certificate and the permission survives every rebuild:

1. Pick a certificate:
   - **An Apple Development certificate**: if you have one (any Xcode-signed-in Apple ID can create one), use it.
   - **A free self-signed certificate**: otherwise, create one. Open **Keychain Access**, choose **Keychain Access → Certificate Assistant → Create a Certificate…**, name it `keymap`, set **Identity Type** to *Self Signed Root* and **Certificate Type** to *Code Signing*.
2. Find its name or SHA-1:
   ```bash
   security find-identity -v -p codesigning
   ```
3. Create an untracked `config.mk` in the repo and set the identity:
   ```bash
   cp config.mk.example config.mk
   # then edit config.mk:  SIGN_IDENTITY = keymap
   ```
4. Run `make install` and grant the permission once more. From now on, `make install` keeps it.

Signing happens locally. The certificate stays in your keychain, and `config.mk` is git-ignored. `keymap status` shows how the installed binary is signed.

Prebuilt universal binaries are attached to [releases](https://github.com/JINZIPING/keymap/releases). They are not notarized, so if you download one in a browser, clear the quarantine flag before running it: `xattr -d com.apple.quarantine keymap`.

## Usage

```text
keymap run         Run in the foreground (Ctrl-C to stop and restore the keyboard)
keymap install     Install the LaunchAgent and start it
keymap uninstall   Stop and remove the LaunchAgent, restoring the keyboard
keymap restart     Restart the LaunchAgent
keymap status      Show whether keymap is running and which rules are active
keymap version     Print the version
```

Logs go to `~/Library/Logs/keymap.log`.

To remove everything:

```bash
make uninstall
```

## Customising

Rules are Swift values in [`Sources/KeymapCore/DefaultConfig.swift`](Sources/KeymapCore/DefaultConfig.swift):

```swift
public static let `default` = Config(
    tapTimeout: 1.0,
    hidRemaps: [
        HIDRemap(from: .capsLock, to: .rightControl),
    ],
    dualRoleModifiers: [
        DualRoleModifier(key: .rightControl, tap: .escape),
    ],
    layers: [
        Layer(trigger: .tab, mappings: [
            .h: .leftArrow, .j: .downArrow, .k: .upArrow, .l: .rightArrow,
        ]),
    ]
)
```

| Rule | What it does | Where it runs |
|---|---|---|
| `HIDRemap` | Swaps one physical key for another, everywhere | HID event system |
| `DualRoleModifier` | A modifier that also types a key when tapped alone. The modifier is never delayed, so chords stay instant. | Event tap |
| `Layer` | While `trigger` is held, the keys in `mappings` are rewritten. Tapping `trigger` alone still types it. | Event tap |

`tapTimeout` is the hold duration after which a tap no longer counts. Hold a dual-role key or layer trigger longer than this and release it, and nothing is typed.

To apply a change:

```bash
make test && make install
```

`make install` rebuilds the binary and restarts the LaunchAgent with the new rules. keymap checks the configuration at startup and refuses to run with an invalid one, for example a layer whose trigger is a modifier.

## How it works

```
physical key ─► HID event system ─► CGEventTap (keymap) ─► apps
                 Caps Lock → Right Control
                                     Right Control tapped alone → + Escape
                                     Tab held: H J K L → arrows
```

- **Separate Control keys**: Caps Lock maps to *Right* Control, so the tap can tell Caps Lock apart from your real Left Control key.
- **Pure decision engine**: every decision is made by `Engine` in `KeymapCore`, a pure state machine with no CoreGraphics dependency, covered by unit tests (`make test`). The `keymap` target only converts between `CGEvent` and the engine.
- **Restoring the keyboard**: on `SIGINT`/`SIGTERM`/`SIGHUP`, keymap removes its `UserKeyMapping` entries. Mappings other tools set for *other* keys are preserved. An existing mapping for Caps Lock itself is replaced while keymap runs, and removed when it stops. After a crash, launchd restarts keymap; to clear the mapping manually, run `keymap uninstall`.
- **Single instance**: only one `keymap run` is active at a time. A second one in the foreground exits; the LaunchAgent waits for it to finish.
- **New devices and wake**: keymap re-applies the HID mapping when a device is attached or the Mac wakes from sleep.

## Limitations

- **Secure input**: while secure input is active (password fields, Terminal's "Secure Keyboard Entry"), macOS does not deliver keystrokes to event taps. Caps Lock still works as Control, but tap-for-Escape and the Tab layer pause until secure input ends.
- **Taps fire on release**: Escape and Tab are typed when you release the key, so holding Tab does not auto-repeat it.
- **Rolled typing**: pressing H/J/K/L before Tab is fully released produces an arrow. Other keys are handled correctly: pressing any other key while Tab is still down types Tab first.
- **Physical Right Control**: on an external keyboard that has one, it behaves like Caps Lock (tap → Escape).

## Troubleshooting

- **`keymap status` says "running but not active yet"**: grant the Accessibility permission. keymap picks it up automatically for 10 minutes after the prompt; if you granted it later, or it is already enabled, run `keymap restart` (or toggle the permission off and on). If this happens after every rebuild, sign the binary with a certificate; see [Keep the permission across rebuilds](#keep-the-permission-across-rebuilds).
- **The keyboard is stuck in a remapped state**: run `keymap uninstall`. As a last resort, run `hidutil property --set '{"UserKeyMapping":[]}'`.

## Development

```bash
swift build          # debug build
swift test           # unit tests for the engine
swift run keymap run # run from the build directory (Ctrl-C to stop; `keymap uninstall` the agent first)
make dist            # universal release tarball in dist/
```

Releases are produced by pushing a `vX.Y.Z` tag that matches `Version.string` in `Sources/keymap/Support.swift`.

## License

[MIT](LICENSE)
