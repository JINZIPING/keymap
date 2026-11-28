/// A macOS virtual key code, as reported by `CGEvent`'s `keyboardEventKeycode` field
/// (the `kVK_*` constants from Carbon's `Events.h`). These are layout-independent
/// positions: `.h` is the key labelled H on an ANSI keyboard.
public struct KeyCode: RawRepresentable, Hashable, Sendable, CustomStringConvertible {
    public let rawValue: UInt16
    public init(rawValue: UInt16) { self.rawValue = rawValue }
    public init(_ rawValue: UInt16) { self.rawValue = rawValue }

    public var description: String { KeyCode.names[self] ?? "key(\(rawValue))" }
}

extension KeyCode {
    public static let a = KeyCode(0x00), b = KeyCode(0x0B), c = KeyCode(0x08), d = KeyCode(0x02)
    public static let e = KeyCode(0x0E), f = KeyCode(0x03), g = KeyCode(0x05), h = KeyCode(0x04)
    public static let i = KeyCode(0x22), j = KeyCode(0x26), k = KeyCode(0x28), l = KeyCode(0x25)
    public static let m = KeyCode(0x2E), n = KeyCode(0x2D), o = KeyCode(0x1F), p = KeyCode(0x23)
    public static let q = KeyCode(0x0C), r = KeyCode(0x0F), s = KeyCode(0x01), t = KeyCode(0x11)
    public static let u = KeyCode(0x20), v = KeyCode(0x09), w = KeyCode(0x0D), x = KeyCode(0x07)
    public static let y = KeyCode(0x10), z = KeyCode(0x06)

    public static let returnKey = KeyCode(0x24), tab = KeyCode(0x30), space = KeyCode(0x31)
    public static let delete = KeyCode(0x33), escape = KeyCode(0x35), forwardDelete = KeyCode(0x75)

    public static let home = KeyCode(0x73), end = KeyCode(0x77)
    public static let pageUp = KeyCode(0x74), pageDown = KeyCode(0x79)
    public static let leftArrow = KeyCode(0x7B), rightArrow = KeyCode(0x7C)
    public static let downArrow = KeyCode(0x7D), upArrow = KeyCode(0x7E)

    public static let command = KeyCode(0x37), rightCommand = KeyCode(0x36)
    public static let shift = KeyCode(0x38), rightShift = KeyCode(0x3C)
    public static let option = KeyCode(0x3A), rightOption = KeyCode(0x3D)
    public static let control = KeyCode(0x3B), rightControl = KeyCode(0x3E)
    public static let capsLock = KeyCode(0x39), function = KeyCode(0x3F)

    /// Keys macOS reports through `flagsChanged` rather than key down/up events.
    public var isModifier: Bool {
        [.command, .rightCommand, .shift, .rightShift, .option, .rightOption,
         .control, .rightControl, .capsLock, .function].contains(self)
    }

    /// Keys whose real key events carry the `fn` and `numericPad` flags.
    public var isNavigationKey: Bool {
        [.leftArrow, .rightArrow, .downArrow, .upArrow,
         .home, .end, .pageUp, .pageDown, .forwardDelete].contains(self)
    }

    static let names: [KeyCode: String] = [
        .a: "a", .b: "b", .c: "c", .d: "d", .e: "e", .f: "f", .g: "g", .h: "h", .i: "i",
        .j: "j", .k: "k", .l: "l", .m: "m", .n: "n", .o: "o", .p: "p", .q: "q", .r: "r",
        .s: "s", .t: "t", .u: "u", .v: "v", .w: "w", .x: "x", .y: "y", .z: "z",
        .returnKey: "return", .tab: "tab", .space: "space", .delete: "delete",
        .escape: "escape", .forwardDelete: "forward_delete",
        .home: "home", .end: "end", .pageUp: "page_up", .pageDown: "page_down",
        .leftArrow: "left", .rightArrow: "right", .downArrow: "down", .upArrow: "up",
        .command: "command", .rightCommand: "right_command", .shift: "shift",
        .rightShift: "right_shift", .option: "option", .rightOption: "right_option",
        .control: "control", .rightControl: "right_control", .capsLock: "caps_lock",
        .function: "fn",
    ]
}

/// The user-visible modifier state of an event. Caps Lock and Fn are deliberately
/// excluded: they do not turn a key press into a chord.
public struct Modifiers: OptionSet, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    public static let shift = Modifiers(rawValue: 1 << 0)
    public static let control = Modifiers(rawValue: 1 << 1)
    public static let option = Modifiers(rawValue: 1 << 2)
    public static let command = Modifiers(rawValue: 1 << 3)
}

/// A HID usage on the Keyboard/Keypad page (0x07), in the 64-bit form that the
/// `UserKeyMapping` property of the HID event system expects (`0x7_0000_00XX`).
/// See the "Keyboard/Keypad Page" table of the USB HID Usage Tables.
public struct HIDUsage: RawRepresentable, Hashable, Sendable, CustomStringConvertible {
    public let rawValue: UInt64
    public init(rawValue: UInt64) { self.rawValue = rawValue }
    public init(keyboardUsage: UInt8) { self.rawValue = 0x7_0000_0000 | UInt64(keyboardUsage) }

    public var description: String {
        HIDUsage.names[self] ?? "usage(0x\(String(rawValue, radix: 16)))"
    }

    public static let capsLock = HIDUsage(keyboardUsage: 0x39)
    public static let escape = HIDUsage(keyboardUsage: 0x29)
    public static let leftControl = HIDUsage(keyboardUsage: 0xE0)
    public static let leftShift = HIDUsage(keyboardUsage: 0xE1)
    public static let leftOption = HIDUsage(keyboardUsage: 0xE2)
    public static let leftCommand = HIDUsage(keyboardUsage: 0xE3)
    public static let rightControl = HIDUsage(keyboardUsage: 0xE4)
    public static let rightShift = HIDUsage(keyboardUsage: 0xE5)
    public static let rightOption = HIDUsage(keyboardUsage: 0xE6)
    public static let rightCommand = HIDUsage(keyboardUsage: 0xE7)

    static let names: [HIDUsage: String] = [
        .capsLock: "caps_lock", .escape: "escape",
        .leftControl: "left_control", .leftShift: "left_shift",
        .leftOption: "left_option", .leftCommand: "left_command",
        .rightControl: "right_control", .rightShift: "right_shift",
        .rightOption: "right_option", .rightCommand: "right_command",
    ]
}
