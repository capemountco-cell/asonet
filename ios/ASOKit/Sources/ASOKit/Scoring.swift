import Foundation

/// Keyword scoring ported from AsoBeast (`apps/api/src/scoring`, AGPL-3.0).
/// Internal scores are on a 0–10 scale and shown ×10 (0–100).
public enum Scoring {
    // MARK: Curves

    public static func clamp(_ v: Double, _ lo: Double = 0, _ hi: Double = 10) -> Double {
        min(hi, max(lo, v))
    }

    // MARK: Difficulty (difficulty.ts, APP_STORE weights)

    public static let difficultyBase = 13.0
    public static let difficultyStrength = 40.0
    public static let difficultyTargeting = 26.0
    public static let strengthFloorRatings = 1_000.0
    public static let strengthCeilingRatings = 1_000_000.0

    /// 0…1 strength of an app from its rating count (log scale, 1k → 0, 1M → 1).
    public static func ratingStrength(_ ratings: Int) -> Double {
        guard ratings > 0 else { return 0 }
        let span = log10(strengthCeilingRatings / strengthFloorRatings)
        return clamp(log10(Double(ratings) / strengthFloorRatings) / span, 0, 1)
    }

    public static func pageStrength(_ apps: [StoreApp]) -> Double {
        let values = apps.compactMap(\.ratingCount).map(ratingStrength)
        return values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
    }

    public static func targetingShare(_ apps: [StoreApp], keyword: String) -> Double {
        guard !apps.isEmpty else { return 0 }
        let hits = apps.filter { titleTargets($0.name, keyword: keyword) }.count
        return Double(hits) / Double(apps.count)
    }

    /// Difficulty on the 1…100 display scale; 0 when the result page is empty.
    public static func difficulty(top10 apps: [StoreApp], keyword: String) -> Int {
        guard !apps.isEmpty else { return 0 }
        let total = difficultyBase
            + difficultyStrength * pageStrength(apps)
            + difficultyTargeting * targetingShare(apps, keyword: keyword)
        return Int(clamp(total.rounded(.towardZero), 1, 100))
    }

    // MARK: Title targeting (serp-signals.ts)

    /// True when the app title contains the keyword as a phrase (plural tolerant).
    public static func titleTargets(_ title: String, keyword: String) -> Bool {
        let words = TextNormalizer.tokenize(keyword)
        guard !words.isEmpty else { return false }
        let tokens = TextNormalizer.tokenize(title)
        guard tokens.count >= words.count else { return false }
        for start in 0...(tokens.count - words.count) {
            var match = true
            for (offset, word) in words.enumerated() where !TextNormalizer.sameWord(tokens[start + offset], word) {
                match = false
                break
            }
            if match { return true }
        }
        return false
    }

    // MARK: Suggest reach (suggest-reach.ts)

    public static let reachByPrefix: [Double] = [6.8, 4.8, 4.4, 4, 3.2, 2.5, 2, 1.6]
    public static let reachListed = 1.0
    public static let reachAbsent = 0.9
    public static var prefixProbeCap: Int { reachByPrefix.count }

    public static func reachScore(_ reach: SuggestReach) -> Double? {
        switch reach {
        case .unavailable: return nil
        case .absent: return reachAbsent
        case .listed: return reachListed
        case let .hit(prefixLength, _):
            let index = Int(clamp(Double(prefixLength), 1, Double(prefixProbeCap))) - 1
            return reachByPrefix[index]
        }
    }

    public static func untypedShare(_ reach: SuggestReach, keyword: String) -> Double? {
        let length = keyword.count
        switch reach {
        case .unavailable: return nil
        case let .hit(prefixLength, _) where length > 0:
            return clamp(1 - Double(prefixLength) / Double(length), 0, 1)
        default: return 0
        }
    }

    // MARK: Traffic / volume (traffic.ts suggestEstimate)

    public static let typicalReach = 2.5
    public static let typicalUntyped = 0.4
    public static let absentTrafficCap = 1.5
    public static let thinSerpResults = 5
    public static let thinSerpTrafficCap = 1.0

    /// Search-volume estimate on 0…10.
    public static func traffic(_ stats: KeywordStats) -> Double {
        guard stats.resultCount > 0 else { return 0 }
        let reach = reachScore(stats.suggest) ?? typicalReach
        let untyped = untypedShare(stats.suggest, keyword: stats.keyword) ?? typicalUntyped
        let blend = 0.5 * reach
            + 1.5 * untyped
            + 1.1 * pageStrength(stats.top10)
            + 1.9 * targetingShare(stats.top10, keyword: stats.keyword)
        let cap = stats.suggest == .absent ? absentTrafficCap : 10
        let estimate = clamp(min(blend, cap))
        return stats.resultCount < thinSerpResults ? min(estimate, thinSerpTrafficCap) : estimate
    }

    public static func volume(_ stats: KeywordStats) -> Int {
        Int(clamp(traffic(stats) * 10, 0, 100).rounded())
    }

    // MARK: Opportunity (opportunity.ts)

    public static let sufficientVolume = 30.0
    public static let reachCurve = 1.25

    public static func opportunity(volume: Int, difficulty: Int) -> Int {
        let reach = pow(clamp(Double(volume) / sufficientVolume, 0, 1), reachCurve)
        let openness = 100 - clamp(Double(difficulty), 0, 100)
        return Int((reach * openness).rounded(.towardZero))
    }

    public static func score(_ stats: KeywordStats) -> KeywordScore {
        let v = volume(stats)
        let d = difficulty(top10: stats.top10, keyword: stats.keyword)
        return KeywordScore(volume: v, difficulty: d, opportunity: opportunity(volume: v, difficulty: d), resultCount: stats.resultCount)
    }

    // MARK: Visibility (visibility.ts)

    public static func positionWeight(_ position: Int?) -> Double {
        guard let position, position >= 1 else { return 0 }
        return 1 / log2(Double(position) + 1)
    }

    /// Traffic-weighted visibility score 0…100 (one decimal).
    /// `volume` is on the 0–100 display scale; unscored keywords weigh 1.
    public static func visibility(_ keywords: [(volume: Int?, position: Int?)]) -> Double {
        var weighted = 0.0
        var total = 0.0
        for k in keywords {
            let traffic = k.volume.map { max(Double($0) / 10, 0.1) } ?? 1
            weighted += traffic * positionWeight(k.position)
            total += traffic
        }
        guard total > 0 else { return 0 }
        return ((weighted / total) * 1000).rounded() / 10
    }

    // MARK: Suggest probing helpers

    /// Prefixes to probe, shortest first (1…8 characters, whole keyword last).
    public static func probePrefixes(for keyword: String) -> [String] {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return [] }
        let chars = Array(trimmed)
        let maxLen = min(prefixProbeCap, chars.count)
        var out: [String] = []
        for len in 1...maxLen {
            let p = String(chars[0..<len])
            if p.last != " " { out.append(p) }
        }
        if !out.contains(trimmed) { out.append(trimmed) }
        return out
    }

    /// Position (1-based) of `keyword` in a list of autocomplete hints, or nil.
    public static func hintPosition(_ hints: [String], keyword: String) -> Int? {
        let key = TextNormalizer.normalize(keyword)
        return hints.firstIndex { TextNormalizer.normalize($0) == key }.map { $0 + 1 }
    }

    /// Ranking position (1-based) of `appId` in a search result list, or nil.
    public static func position(of appId: Int, in results: [StoreApp]) -> Int? {
        results.firstIndex { $0.id == appId }.map { $0 + 1 }
    }
}
