import Foundation

extension String {
    /// Drops Unicode replacement characters (U+FFFD) that JSONDecoder substitutes
    /// for unpaired surrogates left over from a delta-stream split mid-emoji.
    /// Without this, the bubble renders the offending scalar as a missing-glyph
    /// "tofu" even though the rest of the text is intact.
    var chatSafe: String {
        guard unicodeScalars.contains("\u{FFFD}") else { return self }
        let cleaned = unicodeScalars.filter { $0 != "\u{FFFD}" }
        return String(String.UnicodeScalarView(cleaned))
    }
}
