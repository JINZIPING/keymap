/// One entry of the HID event system's `UserKeyMapping` property.
public struct KeyMappingEntry: Hashable, Sendable {
    public var source: UInt64
    public var destination: UInt64
    public init(source: UInt64, destination: UInt64) {
        self.source = source
        self.destination = destination
    }
}

/// How keymap edits `UserKeyMapping`, which other tools (e.g. a manual `hidutil`)
/// may also use. Entries for other source keys are left alone; an existing entry for
/// a key keymap remaps is replaced on apply and deleted on remove.
public enum UserKeyMapping {
    public static func applying(_ remaps: [HIDRemap], to current: [KeyMappingEntry]) -> [KeyMappingEntry] {
        removing(remaps, from: current) + remaps.map(entry)
    }

    public static func removing(_ remaps: [HIDRemap], from current: [KeyMappingEntry]) -> [KeyMappingEntry] {
        let sources = Set(remaps.map(\.from.rawValue))
        return current.filter { !sources.contains($0.source) }
    }

    public static func contains(_ remaps: [HIDRemap], in current: [KeyMappingEntry]) -> Bool {
        Set(remaps.map(entry)).isSubset(of: current)
    }

    private static func entry(_ remap: HIDRemap) -> KeyMappingEntry {
        KeyMappingEntry(source: remap.from.rawValue, destination: remap.to.rawValue)
    }
}
