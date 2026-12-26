import SwiftUI

extension Color {
    static let appBackground   = Color(hex: "0A0A0F")
    static let appCard         = Color(hex: "1C1C24")
    /// Primary text and the base for hairlines / tracks (use with `.opacity`).
    /// Keep plain `.white` for content that sits on a photo.
    static let appForeground   = Color(hex: "FFFFFF")
    /// Primary brand colour: keep decisions, buttons, badges, tints.
    static let appKeep         = Color(hex: "22D3EE")
    /// Cyan button fill, with appOnKeep text on top.
    static let appKeepFill     = Color(hex: "22D3EE")
    static let appKeepDeep     = Color(hex: "06B6D4")
    /// Text and glyphs drawn on a cyan fill. Cyan is too light for white.
    static let appOnKeep       = Color(hex: "083344")
    static let appDelete       = Color(hex: "FF2D78")
    /// Supporting lime: progress bars and space saved only. Never a button,
    /// badge or keep/delete decision.
    static let appAccent       = Color(hex: "A3E635")
    /// Neutral so undo never competes with the keep / delete / progress hues.
    static let appRevert       = Color(hex: "EBEBEB")
    static let appTextSecondary = Color(hex: "8C8C8C")

    init(hex: String) {
        let (r, g, b) = Self.rgb(hex)
        self.init(red: r, green: g, blue: b)
    }

    private static func rgb(_ hex: String) -> (Double, Double, Double) {
        let hex = hex.trimmingCharacters(in: .alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255
        let g = Double((int >> 8)  & 0xFF) / 255
        let b = Double(int         & 0xFF) / 255
        return (r, g, b)
    }
}

extension ShapeStyle where Self == Color {
    static var appBackground: Color      { Color.appBackground }
    static var appCard: Color            { Color.appCard }
    static var appForeground: Color      { Color.appForeground }
    static var appKeep: Color            { Color.appKeep }
    static var appKeepFill: Color        { Color.appKeepFill }
    static var appKeepDeep: Color        { Color.appKeepDeep }
    static var appOnKeep: Color          { Color.appOnKeep }
    static var appDelete: Color          { Color.appDelete }
    static var appAccent: Color          { Color.appAccent }
    static var appRevert: Color          { Color.appRevert }
    static var appTextSecondary: Color   { Color.appTextSecondary }
}
