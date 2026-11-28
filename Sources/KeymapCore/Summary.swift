extension Config {
    /// One human-readable line per rule, for logs and `keymap status`.
    public var summary: [String] {
        hidRemaps.map { "\($0.from) → \($0.to)  (HID level)" }
            + dualRoleModifiers.map { "\($0.key) tapped alone → \($0.tap)" }
            + layers.map { layer in
                let mappings = layer.mappings.map { "\($0.key)→\($0.value)" }.joined(separator: " ")
                return "hold \(layer.trigger): \(mappings)"
            }
    }
}
