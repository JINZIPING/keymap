import Foundation

/// The remapping state machine.
///
/// `Engine` is deliberately pure: it consumes abstract keyboard events and returns
/// what should happen to each one. Translating to and from `CGEvent` is the job of
/// the CLI layer, so every timing and ordering rule can be unit-tested.
public struct Engine: Sendable {
    public enum Input: Equatable, Sendable {
        case keyDown(KeyCode, modifiers: Modifiers, isRepeat: Bool)
        case keyUp(KeyCode)
        /// A modifier key changed state (macOS reports these as `flagsChanged`).
        case modifier(KeyCode, isDown: Bool)
        /// A mouse click or scroll. Counts as "using" a held dual-role modifier, so
        /// Control-click or Control-scroll does not also send Escape.
        case pointerActivity
    }

    public struct Output: Equatable, Sendable {
        public enum Disposition: Equatable, Sendable {
            case pass
            case drop
            /// Deliver the original event with its key code replaced (modifiers kept).
            case rewrite(KeyCode)
        }

        public var disposition: Disposition
        /// Keys to tap (press + release, no modifiers) *before* the original event.
        public var tapsBefore: [KeyCode]
        /// Keys to tap (press + release, no modifiers) *after* the original event.
        public var tapsAfter: [KeyCode]

        public init(_ disposition: Disposition, tapsBefore: [KeyCode] = [], tapsAfter: [KeyCode] = []) {
            self.disposition = disposition
            self.tapsBefore = tapsBefore
            self.tapsAfter = tapsAfter
        }

        public static let pass = Output(.pass)
        public static let drop = Output(.drop)
    }

    private struct HeldKey: Sendable {
        var since: TimeInterval
        var used = false
    }

    private let tapTimeout: TimeInterval
    private let dualRoleTaps: [KeyCode: KeyCode]
    /// Layer mappings keyed by trigger.
    private let layers: [KeyCode: [KeyCode: KeyCode]]

    private var heldDualRoles: [KeyCode: HeldKey] = [:]
    private var activeLayer: (trigger: KeyCode, held: HeldKey)?
    /// Physical keys currently held down whose events are being rewritten. Their
    /// auto-repeat and release must be rewritten the same way even if the layer has
    /// been released in the meantime, otherwise the target key would get stuck.
    private var rewrittenKeys: [KeyCode: KeyCode] = [:]

    /// Duplicate keys are resolved first-wins; `Config.validationErrors()` reports them.
    public init(config: Config) {
        tapTimeout = config.tapTimeout
        dualRoleTaps = Self.firstWins(config.dualRoleModifiers.map { ($0.key, $0.tap) })
        layers = Self.firstWins(config.layers.map { ($0.trigger, Self.firstWins($0.mappings.map { $0 })) })
    }

    private static func firstWins<V>(_ pairs: [(KeyCode, V)]) -> [KeyCode: V] {
        Dictionary(pairs, uniquingKeysWith: { first, _ in first })
    }

    /// Forgets held-key state. Call this whenever events may have been missed, e.g.
    /// after the event tap was disabled by the system.
    ///
    /// `rewrittenKeys` is kept on purpose: forgetting it would deliver the eventual
    /// release of a held key unrewritten, leaving its target (an arrow) stuck down.
    /// A stale entry costs at most one extra rewritten press.
    public mutating func reset() {
        heldDualRoles.removeAll()
        activeLayer = nil
    }

    /// `time` is a monotonic timestamp in seconds.
    public mutating func handle(_ input: Input, at time: TimeInterval) -> Output {
        switch input {
        case let .modifier(key, isDown):
            return handleModifier(key, isDown: isDown, at: time)
        case let .keyDown(key, modifiers, isRepeat):
            markDualRolesUsed()
            return handleKeyDown(key, modifiers: modifiers, isRepeat: isRepeat, at: time)
        case let .keyUp(key):
            return handleKeyUp(key, at: time)
        case .pointerActivity:
            markDualRolesUsed()
            return .pass
        }
    }

    private func isTap(_ held: HeldKey, at time: TimeInterval) -> Bool {
        !held.used && time - held.since < tapTimeout
    }

    // MARK: - Dual-role modifiers

    private mutating func handleModifier(_ key: KeyCode, isDown: Bool, at time: TimeInterval) -> Output {
        // Another modifier going down (including a second dual-role key) makes it a
        // chord. Releases do not: letting go of Shift just before tapping Caps Lock is
        // ordinary rolled typing.
        if isDown { markDualRolesUsed() }
        guard let tap = dualRoleTaps[key] else { return .pass }
        if isDown {
            heldDualRoles[key] = HeldKey(since: time)
            return .pass
        }
        guard let held = heldDualRoles.removeValue(forKey: key) else { return .pass }
        return Output(.pass, tapsAfter: isTap(held, at: time) ? [tap] : [])
    }

    private mutating func markDualRolesUsed() {
        for key in heldDualRoles.keys { heldDualRoles[key]?.used = true }
    }

    // MARK: - Layers

    private mutating func handleKeyDown(
        _ key: KeyCode, modifiers: Modifiers, isRepeat: Bool, at time: TimeInterval
    ) -> Output {
        if let target = rewrittenKeys[key] {
            return Output(.rewrite(target))  // auto-repeat of a rewritten key
        }

        if layers[key] != nil {
            if activeLayer?.trigger == key {
                return .drop  // auto-repeat of the held trigger
            }
            if activeLayer == nil && modifiers.isEmpty && !isRepeat {
                activeLayer = (key, HeldKey(since: time))
                return .drop  // tap or layer is decided on release
            }
            // Otherwise a chorded trigger (Cmd-Tab) or a second trigger while another
            // layer is active: treat it as an ordinary key.
        }

        guard let (trigger, held) = activeLayer else { return .pass }

        if let target = layers[trigger]?[key] {
            activeLayer?.held.used = true
            rewrittenKeys[key] = target
            return Output(.rewrite(target))
        }

        if !held.used {
            // Rolled typing: the trigger was still down when the next ordinary key
            // was pressed. The user meant to type the trigger, so emit it first.
            activeLayer = nil
            return Output(.pass, tapsBefore: [trigger])
        }

        return .pass
    }

    private mutating func handleKeyUp(_ key: KeyCode, at time: TimeInterval) -> Output {
        if let target = rewrittenKeys.removeValue(forKey: key) {
            return Output(.rewrite(target))
        }

        if let (trigger, held) = activeLayer, trigger == key {
            activeLayer = nil
            return Output(.drop, tapsAfter: isTap(held, at: time) ? [key] : [])
        }

        // Includes the release of a trigger whose press was already replayed by the
        // rolled-typing path: a stray key-up is harmless.
        return .pass
    }
}
