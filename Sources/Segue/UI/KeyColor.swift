import SwiftUI
import SegueKit

/// Color means one thing in Segue: the musical key. Neighbours on the wheel have neighbouring colors,
/// so two songs that look alike also mix well. Minor keys are richer, major keys are paler.
struct KeyColor: Hashable {
    /// Highlights, the bright core of a waveform, and text on dark.
    let light: UInt32
    /// Fills, with dark text on them.
    let base: UInt32
    /// Behind white text.
    let rich: UInt32
    /// Text on light.
    let deep: UInt32

    static func of(_ key: CamelotKey?) -> KeyColor {
        guard let key, (1...12).contains(key.number) else { return none }
        return (key.isMinor ? minor : major)[key.number - 1]
    }

    /// The two ends of a waveform's shades: nearly white, and nearly black.
    var pale: UInt32 { Self.middle(light, 0xFFFFFF) }
    var ink: UInt32 { Self.middle(deep, 0) }
    /// Between fills and text, to be seen on light.
    var firm: UInt32 { Self.middle(base, rich) }

    private static func middle(_ a: UInt32, _ b: UInt32) -> UInt32 { ((a >> 1) & 0x7F7F7F) + ((b >> 1) & 0x7F7F7F) }

    /// A song without a key.
    static let none = KeyColor(light: 0xD5D9DE, base: 0xA9AFB7, rich: 0x5D646D, deep: 0x4A5058)

    // Even steps of 30 degrees around the wheel, at one lightness for each ring (oklch).
    private static let minor: [KeyColor] = [
        KeyColor(light: 0xFFC2A0, base: 0xF1935B, rich: 0xA55115, deep: 0x863E05), // 1
        KeyColor(light: 0xF4CA84, base: 0xDAA339, rich: 0x8D6300, deep: 0x704E03), // 2
        KeyColor(light: 0xD5D789, base: 0xB3B543, rich: 0x707105, deep: 0x595905), // 3
        KeyColor(light: 0xAEE2A3, base: 0x7EC36F, rich: 0x3E7D2F, deep: 0x2B641D), // 4
        KeyColor(light: 0x8AE7C7, base: 0x36C9A1, rich: 0x0D7E63, deep: 0x03654E), // 5
        KeyColor(light: 0x79E5EB, base: 0x05C5CD, rich: 0x017B80, deep: 0x026266), // 6
        KeyColor(light: 0x96DCFE, base: 0x36BDF2, rich: 0x00769D, deep: 0x055E7C), // 7
        KeyColor(light: 0xB7D2FE, base: 0x7EAEFE, rich: 0x3C6AB6, deep: 0x2A5397), // 8
        KeyColor(light: 0xD0CAFE, base: 0xAD9EFD, rich: 0x6C5CB1, deep: 0x564692), // 9
        KeyColor(light: 0xEFBCFA, base: 0xD491E3, rich: 0x8C509A, deep: 0x723C7E), // 10
        KeyColor(light: 0xFEBAD9, base: 0xED88BA, rich: 0xA14876, deep: 0x84345F), // 11
        KeyColor(light: 0xFDBFBE, base: 0xF8898A, rich: 0xAA474C, deep: 0x8C3439), // 12
    ]
    private static let major: [KeyColor] = [
        KeyColor(light: 0xFEDDCB, base: 0xFFBD98, rich: 0xAA6237, deep: 0x8A4B24), // 1
        KeyColor(light: 0xFAE1B8, base: 0xEFC785, rich: 0x996F18, deep: 0x7B5600), // 2
        KeyColor(light: 0xE6E9BB, base: 0xD1D48A, rich: 0x7C7D22, deep: 0x61620C), // 3
        KeyColor(light: 0xD0EFC9, base: 0xADDEA2, rich: 0x528747, deep: 0x3D6B32), // 4
        KeyColor(light: 0xBEF2DE, base: 0x8BE2C4, rich: 0x0E8C6D, deep: 0x0B6E56), // 5
        KeyColor(light: 0xB6F1F4, base: 0x7CE1E6, rich: 0x10888D, deep: 0x076B6F), // 6
        KeyColor(light: 0xC5EBFF, base: 0x8DD9FE, rich: 0x1082AB, deep: 0x006789), // 7
        KeyColor(light: 0xD7E6FD, base: 0xB3CFFD, rich: 0x5077B8, deep: 0x3B5D96), // 8
        KeyColor(light: 0xE4E1FE, base: 0xCCC6FF, rich: 0x776BB3, deep: 0x5D5292), // 9
        KeyColor(light: 0xF7D8FE, base: 0xEABAF5, rich: 0x94619F, deep: 0x764980), // 10
        KeyColor(light: 0xFFD8E9, base: 0xFEB4D6, rich: 0xA75A80, deep: 0x874465), // 11
        KeyColor(light: 0xFEDBDA, base: 0xFEBAB8, rich: 0xAF5A5C, deep: 0x8D4446), // 12
    ]
}

/// The key as a color in views.
enum CamelotColor {
    static func tint(_ key: CamelotKey?) -> Color { Color(hex: KeyColor.of(key).base) }
    static func light(_ key: CamelotKey?) -> Color { Color(hex: KeyColor.of(key).light) }
    /// Words and their background in a key badge.
    static func badge(_ key: CamelotKey?) -> (text: Color, fill: Color) {
        let c = KeyColor.of(key)
        return (Color(light: c.deep, dark: c.light), Color(hex: c.base).opacity(0.22))
    }
    /// Bars that stand alone, on light and dark.
    static func bar(_ key: CamelotKey?) -> Color { let c = KeyColor.of(key); return Color(light: c.rich, dark: c.base) }
    /// Letters on `bar`.
    static func onBar(_ key: CamelotKey?) -> Color { Color(light: 0xFFFFFF, dark: KeyColor.of(key).ink) }
    /// The body and the core of a waveform on the Practice page, where one color means one deck.
    static func deck(_ key: CamelotKey?) -> (body: Color, core: Color) {
        let c = KeyColor.of(key)
        return (Color(light: c.deep, dark: c.rich), Color(light: c.base, dark: c.light))
    }
    /// The lows, mids and highs of a waveform: three shades of one color. The highs stand out most from the page:
    /// nearly white on dark, nearly black on light. `tinted` keeps them in color, beside white letters or when faint.
    static func wave(_ key: CamelotKey?, tinted: Bool = false) -> [Color] {
        let c = KeyColor.of(key)
        return [Color(light: c.firm, dark: c.rich), Color(light: c.deep, dark: c.base), Color(light: c.ink, dark: tinted ? c.light : c.pale)]
    }
}
