import Foundation

/// The single source of key names. What AX reports and what the tap sees must map
/// to the same strings, or obeying a lesson never registers.
/// Values follow Apple's headers (Events.h, Menus.h); verify on the Mac (see DESIGN.md).
public enum KeyNames {
    public static let left = 123, right = 124, down = 125, up = 126
    public static let delete = 51, escape = 53, tab = 48, space = 49

    /// Virtual key code -> name, US ANSI layout.
    public static let codes: [Int: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
        11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
        18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7",
        27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P",
        36: "↩", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/",
        45: "N", 46: "M", 47: ".", 48: "Tab", 49: "Space", 50: "`", 51: "⌫", 53: "⎋",
        117: "⌦", 115: "Home", 119: "End", 116: "PgUp", 121: "PgDn",
        123: "←", 124: "→", 125: "↓", 126: "↑",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7",
        100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
    ]

    /// AX menu glyph (kAXMenuItemCmdGlyphAttribute) -> name.
    public static let glyphs: [Int: String] = {
        var g: [Int: String] = [
            0x02: "Tab", 0x04: "↩", 0x09: "Space", 0x0A: "⌦", 0x0B: "↩", 0x17: "⌫", 0x1B: "⎋",
            0x62: "PgUp", 0x64: "←", 0x65: "→", 0x68: "↑", 0x6A: "↓", 0x6B: "PgDn",
        ]
        for i in 0..<12 { g[0x6F + i] = "F\(i + 1)" }
        return g
    }()

    /// A shifted symbol in a menu means base key + ⇧.
    public static let shiftedSymbols: [String: String] = [
        "?": "/", "+": "=", "{": "[", "}": "]", "<": ",", ">": ".", ":": ";", "\"": "'",
        "|": "\\", "_": "-", "~": "`", "!": "1", "@": "2", "#": "3", "$": "4", "%": "5",
        "^": "6", "&": "7", "*": "8", "(": "9", ")": "0",
    ]

    /// AppKit's private-use "function key" characters (NSLeftArrowFunctionKey = U+F702 etc.).
    /// AX reports these as the menu's CmdChar for arrow, F-key, Home/End shortcuts.
    /// Found by the end-to-end test: ⌘← showed up as a bare "⌘".
    public static let functionChars: [UInt32: String] = {
        var m: [UInt32: String] = [
            0xF700: "↑", 0xF701: "↓", 0xF702: "←", 0xF703: "→",
            0xF728: "⌦", 0xF729: "Home", 0xF72B: "End", 0xF72C: "PgUp", 0xF72D: "PgDn",
        ]
        for i in 0..<12 { m[0xF704 + UInt32(i)] = "F\(i + 1)" }
        return m
    }()

    public static func name(_ code: Int) -> String { codes[code] ?? "key\(code)" }
}
