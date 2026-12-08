import Foundation

/// App Store metadata limits (AsoBeast `aso/limits.ts`).
public enum MetadataLimits {
    public static let title = 30
    public static let subtitle = 30
    public static let keywordField = 100
    public static let promotionalText = 170
    public static let description = 4000
    public static let underUtilizedRatio = 0.7
}

/// Keyword-field tools (AsoBeast `aso/keyword-field.ts`).
public enum KeywordField {
    public struct Parsed: Equatable, Sendable {
        public var phrases: [String]
        public var duplicatesRemoved: Int
    }

    /// Splits on commas, normalises and removes duplicates while keeping order.
    public static func parse(_ text: String) -> Parsed {
        let parts = text.split(separator: ",", omittingEmptySubsequences: false)
            .map { TextNormalizer.normalize(String($0)) }
            .filter { !$0.isEmpty }
        var seen = Set<String>()
        var phrases: [String] = []
        for p in parts where seen.insert(p).inserted { phrases.append(p) }
        return Parsed(phrases: phrases, duplicatesRemoved: parts.count - phrases.count)
    }

    public static func chars(_ phrases: [String]) -> Int { phrases.joined(separator: ",").count }

    /// Greedily keeps phrases that still fit within the 100-character limit.
    public static func pack(_ phrases: [String], limit: Int = MetadataLimits.keywordField) -> [String] {
        var packed: [String] = []
        for phrase in phrases where chars(packed + [phrase]) <= limit { packed.append(phrase) }
        return packed
    }

    /// Produces an optimised keyword field:
    /// single words, no spaces, no duplicates, nothing already in the title/subtitle,
    /// no function words, no plural twins, packed to the limit.
    /// `priority` words (e.g. from uncovered tracked keywords) are placed first.
    public static func optimize(field: String, title: String, subtitle: String, priority: [String] = []) -> String {
        let indexed = Set((TextNormalizer.tokenize(title) + TextNormalizer.tokenize(subtitle)).map(TextNormalizer.singular))
        var seen = Set<String>()
        var words: [String] = []
        let candidates = priority.flatMap(TextNormalizer.tokenize) + parse(field).phrases.flatMap { $0.split(separator: " ").map(String.init) }
        for word in candidates {
            let s = TextNormalizer.singular(word)
            guard !TextNormalizer.isStopword(word), !indexed.contains(s), !GenericWords.contains(word), seen.insert(s).inserted else { continue }
            words.append(word)
        }
        return pack(words).joined(separator: ",")
    }

    static let GenericWords: Set<String> = ["app", "apps", "free", "best", "top", "new", "iphone", "ipad"]
}

/// Keyword coverage: does the indexed metadata contain every word of a keyword?
/// Apple combines title, subtitle and keyword-field words, so a keyword is
/// "covered" when all its content words appear anywhere across those fields.
public enum Coverage {
    public static func indexedWords(title: String, subtitle: String, keywordField: String) -> Set<String> {
        let words = TextNormalizer.tokenize(title) + TextNormalizer.tokenize(subtitle)
            + KeywordField.parse(keywordField).phrases.flatMap { $0.split(separator: " ").map(String.init) }
        return Set(words.map(TextNormalizer.singular))
    }

    public static func isCovered(_ keyword: String, indexed: Set<String>) -> Bool {
        let words = TextNormalizer.contentTokens(keyword)
        let required = words.isEmpty ? TextNormalizer.tokenize(keyword) : words
        guard !required.isEmpty else { return false }
        return required.allSatisfy { indexed.contains(TextNormalizer.singular($0)) }
    }

    /// Words of the keyword that are not yet indexed.
    public static func missingWords(_ keyword: String, indexed: Set<String>) -> [String] {
        TextNormalizer.contentTokens(keyword).filter { !indexed.contains(TextNormalizer.singular($0)) }
    }
}

/// Metadata linter (subset of AsoBeast `aso/lint.ts` App Store rules).
public enum MetadataLint {
    public enum Severity: String, Codable, Sendable, Comparable {
        case error, warn, info
        private var order: Int { self == .error ? 0 : self == .warn ? 1 : 2 }
        public static func < (l: Severity, r: Severity) -> Bool { l.order < r.order }
    }

    public struct Issue: Hashable, Identifiable, Sendable {
        public var id: String { "\(field)-\(rule)-\(offendingText ?? "")" }
        public var field: String
        public var rule: String
        public var severity: Severity
        public var message: String
        public var offendingText: String?
    }

    public static func lint(title: String, subtitle: String, keywordField: String, brand: String? = nil) -> [Issue] {
        var issues: [Issue] = []
        func add(_ field: String, _ rule: String, _ sev: Severity, _ msg: String, _ text: String? = nil) {
            issues.append(Issue(field: field, rule: rule, severity: sev, message: msg, offendingText: text))
        }

        // Length limits
        for (name, value, limit) in [("Title", title, MetadataLimits.title), ("Subtitle", subtitle, MetadataLimits.subtitle), ("Keywords", keywordField, MetadataLimits.keywordField)] {
            let n = value.count
            if n > limit {
                add(name, "over-limit", .error, "\(name) is \(n) characters; the limit is \(limit).")
            } else if n == 0 {
                add(name, "empty", name == "Keywords" ? .error : .warn, "\(name) is empty — you're leaving ranking power unused.")
            } else if Double(n) < Double(limit) * MetadataLimits.underUtilizedRatio {
                add(name, "under-utilized", .info, "\(name) uses \(n) of \(limit) characters. Add more relevant keywords.")
            }
        }

        // Keyword-field hygiene
        if keywordField.contains(", ") || keywordField.contains(" ,") {
            add("Keywords", "space-after-comma", .warn, "Remove spaces around commas — they count against the 100 characters.")
        }
        let parsed = KeywordField.parse(keywordField)
        if parsed.duplicatesRemoved > 0 {
            add("Keywords", "duplicate", .warn, "\(parsed.duplicatesRemoved) duplicate keyword(s) in the field.")
        }
        let titleWords = Set((TextNormalizer.tokenize(title) + TextNormalizer.tokenize(subtitle)).map(TextNormalizer.singular))
        let fieldWords = parsed.phrases.flatMap { $0.split(separator: " ").map(String.init) }
        var seenSingular = [String: String]()
        for word in fieldWords {
            let s = TextNormalizer.singular(word)
            if titleWords.contains(s) {
                add("Keywords", "repeats-title", .warn, "“\(word)” is already in the title or subtitle — Apple indexes it once.", word)
            }
            if let prior = seenSingular[s], prior != word {
                add("Keywords", "plural-twin", .info, "“\(prior)” and “\(word)” are singular/plural twins; keep one.", word)
            }
            seenSingular[s] = seenSingular[s] ?? word
            if TextNormalizer.isStopword(word) {
                add("Keywords", "stopword", .info, "“\(word)” is a function word and wastes space.", word)
            }
            if KeywordField.GenericWords.contains(word) {
                add("Keywords", "generic", .info, "“\(word)” is generic; Apple already matches it or it rarely converts.", word)
            }
        }
        if let brand, !brand.isEmpty {
            let brandWords = Set(TextNormalizer.tokenize(brand))
            for word in fieldWords where brandWords.contains(word) && !titleWords.contains(TextNormalizer.singular(word)) {
                add("Keywords", "brand", .info, "Your brand “\(word)” is in the keyword field; it usually ranks from the title already.", word)
            }
        }

        // Title/subtitle style
        for (name, value) in [("Title", title), ("Subtitle", subtitle)] {
            if value.contains("™") || value.contains("®") {
                add(name, "special-chars", .info, "Trademark symbols use characters without adding ranking value.")
            }
            if value.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation }) {
                add(name, "emoji", .warn, "Apple often rejects emoji in the \(name.lowercased()).")
            }
            if value.range(of: #"#\s?1(?!\d)"#, options: .regularExpression) != nil {
                add(name, "rank-claim", .warn, "Ranking claims like “#1” can be rejected in review.")
            }
        }
        let tw = TextNormalizer.contentTokens(title).map(TextNormalizer.singular)
        let sw = TextNormalizer.contentTokens(subtitle).map(TextNormalizer.singular)
        let repeated = Set(tw).intersection(sw)
        for word in repeated.sorted() {
            add("Subtitle", "repeats-title", .warn, "“\(word)” appears in both title and subtitle; use the space for a new keyword.", word)
        }
        return issues.sorted { $0.severity < $1.severity }
    }
}

/// Suggests keyword candidates from an app's own metadata (n-grams of content words).
public enum KeywordIdeas {
    public static func fromMetadata(name: String, description: String, limit: Int = 30) -> [String] {
        var counts = [String: Int]()
        let titleTokens = TextNormalizer.contentTokens(name)
        for t in titleTokens where t.count >= 3 { counts[t, default: 0] += 5 }
        for sentence in description.split(whereSeparator: { ".!?\n•".contains($0) }) {
            let tokens = TextNormalizer.contentTokens(String(sentence)).filter { $0.count >= 3 && Int($0) == nil }
            for t in tokens { counts[t, default: 0] += 1 }
            if tokens.count >= 2 {
                for i in 0..<(tokens.count - 1) { counts["\(tokens[i]) \(tokens[i + 1])", default: 0] += 2 }
            }
        }
        return counts.filter { $0.value >= 2 }
            .sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .prefix(limit).map(\.key)
    }
}

/// Parses App Store IDs from numbers or store URLs.
public enum AppIDParser {
    public static func parse(_ input: String) -> Int? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let n = Int(trimmed), n > 0 { return n }
        if let range = trimmed.range(of: #"id(\d{5,})"#, options: .regularExpression) {
            return Int(trimmed[range].dropFirst(2))
        }
        return nil
    }
}
