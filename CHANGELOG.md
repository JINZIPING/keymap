# Changelog

## 0.1.0

First release.

- Caps Lock: Control when chorded, Escape when tapped alone.
- Tab layer: Tab + H/J/K/L → arrow keys; Tab alone still types Tab.
- Rules are Swift values in `DefaultConfig.swift`, validated at startup.
- `run`, `install`, `uninstall`, `restart`, `status`, `version` commands; LaunchAgent
  install; only one `keymap run` is active at a time.
- HID mapping re-applied when devices are attached and after wake; on exit only the
  entries for keys keymap remaps are removed.
- Optional code signing (`SIGN_IDENTITY` in `config.mk`) so the Accessibility
  permission survives rebuilds.
