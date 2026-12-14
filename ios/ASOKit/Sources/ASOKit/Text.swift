import Foundation

/// Text helpers shared by scoring, keyword-field tools and the metadata linter.
/// Ported from AsoBeast's `packages/shared/src/text.ts` semantics: lower-case,
/// diacritic-folded, punctuation collapsed to single spaces.
public enum TextNormalizer {
    /// Common English function words that Apple ignores or that waste keyword-field space.
    public static let stopwords: Set<String> = [
        "a", "an", "and", "are", "as", "at", "be", "by", "for", "from", "in", "into",
        "is", "it", "its", "of", "on", "or", "the", "to", "with", "your", "you", "my",
        "our", "this", "that", "&",
    ]

    /// Lower-cases, folds diacritics and turns every run of non letters/digits into one space.
    public static func normalize(_ text: String) -> String {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX")).lowercased()
        var out = ""
        out.reserveCapacity(folded.count)
        var lastWasSpace = true
        for scalar in folded.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                out.unicodeScalars.append(scalar)
                lastWasSpace = false
            } else if !lastWasSpace {
                out.append(" ")
                lastWasSpace = true
            }
        }
        if out.hasSuffix(" ") { out.removeLast() }
        return out
    }

    /// Normalised words.
    public static func tokenize(_ text: String) -> [String] {
        let n = normalize(text)
        return n.isEmpty ? [] : n.split(separator: " ").map(String.init)
    }

    public static func isStopword(_ word: String) -> Bool { stopwords.contains(word) }

    /// Words with function words removed.
    public static func contentTokens(_ text: String) -> [String] {
        tokenize(text).filter { !isStopword($0) }
    }

    /// Apple matches singular and plural forms; treat them as the same word.
    public static func sameWord(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        return singular(a) == singular(b)
    }

    /// Very small English singulariser, enough for ASO plural de-duplication.
    public static func singular(_ word: String) -> String {
        guard word.count > 3 else { return word }
        if word.hasSuffix("ies"), word.count > 4 { return String(word.dropLast(3)) + "y" }
        if word.hasSuffix("sses") || word.hasSuffix("shes") || word.hasSuffix("ches") || word.hasSuffix("xes") || word.hasSuffix("zes") {
            return String(word.dropLast(2))
        }
        if word.hasSuffix("ss") || word.hasSuffix("us") || word.hasSuffix("is") { return word }
        if word.hasSuffix("s") { return String(word.dropLast()) }
        return word
    }

    /// Character count as the stores count it (grapheme clusters).
    public static func charCount(_ text: String) -> Int { text.count }
}
