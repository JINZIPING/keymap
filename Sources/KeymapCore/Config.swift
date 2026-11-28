import Foundation

/// The complete set of remapping rules. The shipped rules are `Config.default`.
public struct Config: Sendable {
    /// Hold a key longer than this and release it without pressing anything else,
    /// and its "tap" action is suppressed (you changed your mind).
    public var tapTimeout: TimeInterval

    /// Remaps applied by the HID event system itself, before any app or event tap
    /// sees the key. They work everywhere (including secure input fields) but can
    /// only swap one physical key for another.
    public var hidRemaps: [HIDRemap]

    /// Modifier keys that additionally produce a key when tapped on their own.
    public var dualRoleModifiers: [DualRoleModifier]

    /// Momentary layers: while the trigger key is held, the mapped keys are rewritten.
    public var layers: [Layer]

    public init(
        tapTimeout: TimeInterval = 1.0,
        hidRemaps: [HIDRemap] = [],
        dualRoleModifiers: [DualRoleModifier] = [],
        layers: [Layer] = []
    ) {
        self.tapTimeout = tapTimeout
        self.hidRemaps = hidRemaps
        self.dualRoleModifiers = dualRoleModifiers
        self.layers = layers
    }
}

/// Make the physical key `from` behave as the physical key `to`.
public struct HIDRemap: Sendable {
    public var from: HIDUsage
    public var to: HIDUsage
    public init(from: HIDUsage, to: HIDUsage) {
        self.from = from
        self.to = to
    }
}

/// A modifier key (as macOS sees it, i.e. after `hidRemaps`) that also emits `tap`
/// when pressed and released with nothing else in between.
///
/// The modifier itself is never delayed: it goes down immediately, so chords such as
/// Control-C work at full speed. Only the extra `tap` key is synthesized on release.
public struct DualRoleModifier: Sendable {
    public var key: KeyCode
    public var tap: KeyCode
    public init(key: KeyCode, tap: KeyCode) {
        self.key = key
        self.tap = tap
    }
}

/// While `trigger` is held, keys in `mappings` are rewritten (modifiers are kept, so
/// Shift+trigger+H selects leftwards). Tapping `trigger` alone still types it.
///
/// The layer only activates when `trigger` is pressed with no modifiers held, so
/// shortcuts like Command-Tab or Shift-Tab keep working untouched.
public struct Layer: Sendable {
    public var trigger: KeyCode
    /// Ordered as written. Unlike a dictionary literal, a duplicated key is reported by
    /// validation instead of crashing at startup.
    public var mappings: KeyValuePairs<KeyCode, KeyCode>
    public init(trigger: KeyCode, mappings: KeyValuePairs<KeyCode, KeyCode>) {
        self.trigger = trigger
        self.mappings = mappings
    }
}
