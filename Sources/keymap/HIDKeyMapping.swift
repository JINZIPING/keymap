import Foundation
import IOKit.hidsystem
import KeymapCore

/// Reads and writes the HID event system's `UserKeyMapping` property — the same
/// mechanism `hidutil property --set` uses. See `UserKeyMapping` for the merge rules.
@MainActor
final class HIDKeyMapping {
    private static let propertyKey = "UserKeyMapping" as CFString
    private static let sourceKey = "HIDKeyboardModifierMappingSrc"
    private static let destinationKey = "HIDKeyboardModifierMappingDst"

    private let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
    private let remaps: [HIDRemap]

    init(remaps: [HIDRemap]) {
        self.remaps = remaps
    }

    var isApplied: Bool {
        UserKeyMapping.contains(remaps, in: read())
    }

    func apply() {
        write(UserKeyMapping.applying(remaps, to: read()))
    }

    func remove() {
        write(UserKeyMapping.removing(remaps, from: read()))
    }

    private func read() -> [KeyMappingEntry] {
        let raw = IOHIDEventSystemClientCopyProperty(client, Self.propertyKey) as? [[String: Any]] ?? []
        return raw.compactMap { entry in
            guard let source = (entry[Self.sourceKey] as? NSNumber)?.uint64Value,
                  let destination = (entry[Self.destinationKey] as? NSNumber)?.uint64Value
            else { return nil }
            return KeyMappingEntry(source: source, destination: destination)
        }
    }

    private func write(_ entries: [KeyMappingEntry]) {
        let raw: [[String: Any]] = entries.map {
            [Self.sourceKey: NSNumber(value: $0.source), Self.destinationKey: NSNumber(value: $0.destination)]
        }
        if !IOHIDEventSystemClientSetProperty(client, Self.propertyKey, raw as CFArray) {
            Log.error("failed to set HID UserKeyMapping")
        }
    }
}
