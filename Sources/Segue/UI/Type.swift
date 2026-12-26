import SwiftUI

/// Titles and big numbers are in Outfit, which has the circles and straight lines of the name (`Wordmark`).
/// Everything else, song names too, is in the system's font: it reads better when small, and its columns line up.
/// The font is in Fonts/. build.sh puts it in the app, and ATSApplicationFontsPath in Info.plist.in loads it.
/// Letters it does not have come from the system's font.
extension Font {
    /// The title of a page.
    static let pageTitle = outfit(28, .largeTitle)
    /// The title of a large card or a sheet, and its main numbers.
    static let cardTitle = outfit(23, .title)
    /// The title of a section, and the numbers in a row.
    static let sectionTitle = outfit(18, .title2)
    /// The title of a small part, like a shelf or a question.
    static let partTitle = outfit(16, .title3)

    static let titleFamily = "Outfit"

    private static func outfit(_ size: CGFloat, _ style: TextStyle) -> Font {
        custom(titleFamily, size: size, relativeTo: style).weight(.semibold)
    }
}
