import CoreGraphics
import Foundation
import KeymapCore

/// Bridges a `CGEventTap` to the pure `Engine`: converts each `CGEvent` into an
/// `Engine.Input`, then carries out the returned `Engine.Output`.
@MainActor
final class Remapper {
    /// Stamped into `eventSourceUserData` of every event we synthesize, so the tap
    /// lets its own events through instead of processing them again.
    private static let syntheticMarker: Int64 = 0x6B65_796D_6170  // "keymap"

    private static let eventMask: CGEventMask = [
        CGEventType.keyDown, .keyUp, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel,
    ].reduce(0) { $0 | (1 << $1.rawValue) }

    private var engine: Engine
    private var tap: CFMachPort?
    private let source = CGEventSource(stateID: .hidSystemState)

    init(config: Config) {
        engine = Engine(config: config)
    }

    /// Installs the event tap. Returns false when macOS refuses it, which in practice
    /// means the Accessibility permission has not been granted (yet).
    func start() -> Bool {
        guard tap == nil else { return true }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: Self.eventMask,
            callback: { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let remapper = Unmanaged<Remapper>.fromOpaque(refcon).takeUnretainedValue()
                // Event taps fire on the run loop they were added to: the main one.
                nonisolated(unsafe) let event = event
                nonisolated(unsafe) var result: Unmanaged<CGEvent>?
                MainActor.assumeIsolated { result = remapper.process(type, event) }
                return result
            },
            userInfo: refcon
        ) else { return false }

        self.tap = tap
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    private func process(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // macOS disables taps that are too slow or while secure input starts.
            // Events may have been missed, so any held-key state is now unreliable.
            Log.warn("event tap disabled by the system (type \(type.rawValue)); re-enabling")
            engine.reset()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }

        if event.getIntegerValueField(.eventSourceUserData) == Self.syntheticMarker {
            return Unmanaged.passUnretained(event)
        }

        guard let input = Self.input(for: type, event) else {
            return Unmanaged.passUnretained(event)
        }
        let output = engine.handle(input, at: ProcessInfo.processInfo.systemUptime)
        return perform(output, on: event)
    }

    private func perform(_ output: Engine.Output, on event: CGEvent) -> Unmanaged<CGEvent>? {
        if case let .rewrite(key) = output.disposition {
            Self.rewrite(event, to: key)
        }

        if !output.tapsBefore.isEmpty {
            // Returning the event would deliver it ahead of anything we post now, so
            // re-post it behind the synthesized keys to preserve the order.
            output.tapsBefore.forEach(postTap)
            if output.disposition != .drop { repost(event) }
            output.tapsAfter.forEach(postTap)
            return nil
        }

        output.tapsAfter.forEach(postTap)
        return output.disposition == .drop ? nil : Unmanaged.passUnretained(event)
    }

    // MARK: - CGEvent conversion

    private static func input(for type: CGEventType, _ event: CGEvent) -> Engine.Input? {
        let key = KeyCode(UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode)))
        switch type {
        case .keyDown:
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            return .keyDown(key, modifiers: modifiers(of: event.flags), isRepeat: isRepeat)
        case .keyUp:
            return .keyUp(key)
        case .flagsChanged:
            return .modifier(key, isDown: isModifierDown(key, flags: event.flags))
        case .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel:
            return .pointerActivity
        default:
            return nil
        }
    }

    private static func modifiers(of flags: CGEventFlags) -> Modifiers {
        var result: Modifiers = []
        if flags.contains(.maskShift) { result.insert(.shift) }
        if flags.contains(.maskControl) { result.insert(.control) }
        if flags.contains(.maskAlternate) { result.insert(.option) }
        if flags.contains(.maskCommand) { result.insert(.command) }
        return result
    }

    /// Device-dependent modifier bits (`NX_DEVICE*KEYMASK` in IOLLEvent.h). They tell
    /// left and right modifiers apart, which the generic flags cannot.
    private static let deviceModifierMasks: [KeyCode: UInt64] = [
        .control: 0x0001, .shift: 0x0002, .rightShift: 0x0004, .command: 0x0008,
        .rightCommand: 0x0010, .option: 0x0020, .rightOption: 0x0040, .rightControl: 0x2000,
    ]

    private static func isModifierDown(_ key: KeyCode, flags: CGEventFlags) -> Bool {
        if let mask = deviceModifierMasks[key] { return flags.rawValue & mask != 0 }
        switch key {
        case .capsLock: return flags.contains(.maskAlphaShift)
        case .function: return flags.contains(.maskSecondaryFn)
        default: return false
        }
    }

    /// Real navigation-key events carry these flags; synthesized ones must match.
    private static let navigationFlags: CGEventFlags = [.maskSecondaryFn, .maskNumericPad]

    private static func rewrite(_ event: CGEvent, to key: KeyCode) {
        event.setIntegerValueField(.keyboardEventKeycode, value: Int64(key.rawValue))
        if key.isNavigationKey {
            event.flags.formUnion(navigationFlags)
        } else {
            event.flags.subtract(navigationFlags)
        }
    }

    // MARK: - Synthesizing events

    private func postTap(_ key: KeyCode) {
        for isDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: key.rawValue, keyDown: isDown)
            else { continue }
            event.flags = key.isNavigationKey ? Self.navigationFlags : []
            event.setIntegerValueField(.eventSourceUserData, value: Self.syntheticMarker)
            event.post(tap: .cghidEventTap)
        }
    }

    private func repost(_ event: CGEvent) {
        guard let copy = event.copy() else { return }
        copy.setIntegerValueField(.eventSourceUserData, value: Self.syntheticMarker)
        copy.post(tap: .cghidEventTap)
    }
}
