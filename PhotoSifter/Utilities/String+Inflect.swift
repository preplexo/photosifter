import Foundation

extension String {
    /// A localized string with automatic grammar agreement applied, for
    /// `^[\(count) photo](inflect: true)` keys used outside a SwiftUI `Text`.
    /// `String(localized:)` alone leaves the markdown in place.
    static func inflected(_ key: String.LocalizationValue) -> String {
        String(AttributedString(localized: key).characters)
    }
}
