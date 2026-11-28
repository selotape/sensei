import Foundation

/// Modifier keys. Our own bits, independent of CGEventFlags and AX masks.
public struct Mods: OptionSet, Hashable, Codable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let control = Mods(rawValue: 1 << 0)
    public static let option  = Mods(rawValue: 1 << 1)
    public static let shift   = Mods(rawValue: 1 << 2)
    public static let command = Mods(rawValue: 1 << 3)

    /// Apple's display order: ⌃ ⌥ ⇧ ⌘.
    public var symbols: String {
        var s = ""
        if contains(.control) { s += "⌃" }
        if contains(.option) { s += "⌥" }
        if contains(.shift) { s += "⇧" }
        if contains(.command) { s += "⌘" }
        return s
    }
}

/// A key plus modifiers, e.g. ⇧⌘N. `key` is a canonical name from KeyNames.
public struct Shortcut: Hashable, Codable, CustomStringConvertible {
    public var mods: Mods
    public var key: String

    public init(_ mods: Mods, _ key: String) {
        self.mods = mods
        self.key = key
    }

    public var description: String { mods.symbols + key }

    /// Builds a shortcut from an AX menu item's attributes.
    /// Returns nil when no shortcut can be read, or when it has no modifiers left.
    public static func fromAXMenu(char: String?, glyph: Int?, virtualKey: Int?, axModifiers: Int) -> Shortcut? {
        var mods = Mods()
        if axModifiers & (1 << 3) == 0 { mods.insert(.command) }  // bit 3 = "no command"
        if axModifiers & (1 << 0) != 0 { mods.insert(.shift) }
        if axModifiers & (1 << 1) != 0 { mods.insert(.option) }
        if axModifiers & (1 << 2) != 0 { mods.insert(.control) }

        var key: String?
        if let c = char, c.unicodeScalars.count == 1, let fk = KeyNames.functionChars[c.unicodeScalars.first!.value] {
            key = fk
        } else if let c = char, !c.isEmpty,
                  c.unicodeScalars.allSatisfy({ $0.value >= 0x20 && $0.value != 0x7F && !(0xE000...0xF8FF).contains($0.value) }) {
            if let base = KeyNames.shiftedSymbols[c] {
                key = base
                mods.insert(.shift)
            } else {
                key = c.uppercased()
            }
        } else if let g = glyph, let name = KeyNames.glyphs[g] {
            key = name
        } else if let v = virtualKey, let name = KeyNames.codes[v] {
            key = name
        }

        guard let k = key, !mods.isEmpty else { return nil }
        return Shortcut(mods, k)
    }
}
