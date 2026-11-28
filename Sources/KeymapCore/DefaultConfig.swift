// The rules keymap ships with. Edit this file to customise, then rebuild.

extension Config {
    public static let `default` = Config(
        tapTimeout: 1.0,

        // Caps Lock becomes a real Control key at the HID level. Right Control is used
        // (not Left) so the event tap can tell "Caps Lock" apart from the physical Left
        // Control key, which keeps behaving normally.
        hidRemaps: [
            HIDRemap(from: .capsLock, to: .rightControl),
        ],

        // ...and tapping it on its own sends Escape.
        dualRoleModifiers: [
            DualRoleModifier(key: .rightControl, tap: .escape),
        ],

        // Hold Tab for Vim-style arrows.
        layers: [
            Layer(trigger: .tab, mappings: [
                .h: .leftArrow,
                .j: .downArrow,
                .k: .upArrow,
                .l: .rightArrow,
            ]),
        ]
    )
}
