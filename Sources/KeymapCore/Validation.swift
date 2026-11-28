extension Config {
    /// Problems that would make the configuration behave surprisingly.
    public func validationErrors() -> [String] {
        var errors: [String] = []

        if tapTimeout <= 0 {
            errors.append("tapTimeout must be positive (got \(tapTimeout))")
        }

        for source in duplicates(in: hidRemaps.map(\.from)) {
            errors.append("HID usage \(source) is remapped more than once")
        }

        for rule in dualRoleModifiers where !rule.key.isModifier {
            errors.append("dual-role key \(rule.key) is not a modifier; use a layer instead")
        }
        for key in duplicates(in: dualRoleModifiers.map(\.key)) {
            errors.append("dual-role key \(key) is defined more than once")
        }

        for layer in layers {
            if layer.trigger.isModifier {
                errors.append("layer trigger \(layer.trigger) is a modifier; use a dual-role modifier instead")
            }
            let sources = layer.mappings.map(\.key)
            if sources.contains(layer.trigger) {
                errors.append("layer \(layer.trigger) maps its own trigger key")
            }
            for key in sources where key.isModifier {
                errors.append("layer \(layer.trigger) maps modifier \(key), which a layer cannot rewrite")
            }
            for key in duplicates(in: sources) {
                errors.append("layer \(layer.trigger) maps \(key) more than once")
            }
        }
        for trigger in duplicates(in: layers.map(\.trigger)) {
            errors.append("layer trigger \(trigger) is defined more than once")
        }

        return errors
    }
}

/// Elements occurring more than once, in order of their second occurrence.
private func duplicates<T: Hashable>(in items: [T]) -> [T] {
    var seen = Set<T>()
    var reported = Set<T>()
    return items.filter { !seen.insert($0).inserted && reported.insert($0).inserted }
}
