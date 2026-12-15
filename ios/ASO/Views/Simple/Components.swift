import SwiftUI
import ASOKit

// Shared building blocks for the simplified screens: plain-words ranks, change
// arrows that always come with a word, and big readable section headings.

enum RankWords {
    /// Where an app shows up for a search, in words.
    static func place(_ position: Int?) -> String {
        guard let p = position else { return "Not in the top 200" }
        switch p {
        case 1: return "First result"
        case 2: return "Second result"
        case 3: return "Third result"
        case 4...10: return "In the top 10"
        case 11...25: return "In the top 25"
        case 26...50: return "In the top 50"
        default: return "Result \(p)"
        }
    }

    /// "Up 3 places" / "Down 2 places" / nil when unchanged.
    static func change(_ delta: Int?) -> String? {
        guard let d = delta, d != 0 else { return nil }
        let n = abs(d)
        return "\(d > 0 ? "Up" : "Down") \(n) place\(n == 1 ? "" : "s")"
    }
}

/// Section heading used on every screen (20pt bold), with an optional trailing control.
struct Heading<Trailing: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title3.weight(.bold)).foregroundStyle(DS.text)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(DS.textSecondary) }
            }
            Spacer(minLength: 8)
            trailing
        }
    }
}

extension Heading where Trailing == EmptyView {
    init(_ title: String, subtitle: String? = nil) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

/// Large page title drawn inside the content on the Mac (the iPhone uses the navigation bar).
struct MacPageTitle: View {
    let title: String
    var body: some View {
        if DS.isMac {
            Text(title).font(.largeTitle.weight(.heavy)).foregroundStyle(DS.text)
                .accessibilityAddTraits(.isHeader)
        }
    }
}

/// Rank in a pill: green for the top 3, blue for the top 10, grey otherwise.
struct RankPill: View {
    let position: Int?
    var body: some View {
        let (fill, ink): (Color, Color) = {
            guard let p = position else { return (DS.neutralSoft, DS.textSecondary) }
            switch p {
            case 1...3: return (DS.positiveSoft, DS.positiveInk)
            case 4...10: return (DS.accentSoft, DS.text)
            default: return (DS.neutralSoft, DS.text)
            }
        }()
        Text(position.map { "#\($0)" } ?? "—")
            .font(.body.weight(.bold)).monospacedDigit()
            .foregroundStyle(ink)
            .padding(.horizontal, 10)
            .frame(minWidth: 54, minHeight: 34)
            .background(fill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityLabel(position.map { "Rank \($0)" } ?? "Not ranked")
    }
}

/// Arrow plus words, so a change never relies on colour alone.
struct ChangeLabel: View {
    let delta: Int?
    var unchanged: String? = nil
    var body: some View {
        if let words = RankWords.change(delta), let d = delta {
            Label(words, systemImage: d > 0 ? "arrow.up" : "arrow.down")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(d > 0 ? DS.positive : DS.negative)
                .labelStyle(.titleAndIcon)
        } else if let unchanged {
            Text(unchanged).font(.subheadline).foregroundStyle(DS.textSecondary)
        }
    }
}

/// Compact change for list rows: arrow and number in a capsule that never wraps.
/// VoiceOver still reads it in words ("Down 3 places").
struct ChangeChip: View {
    let delta: Int?
    var body: some View {
        if let d = delta, d != 0, let words = RankWords.change(d) {
            DeltaBadge(delta: d)
                .fixedSize()
                .accessibilityLabel(words)
        }
    }
}

/// One plain-sentence insight with an icon in a tinted circle.
struct InsightRow: View {
    enum Tone { case up, down, info }
    let tone: Tone
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.body.weight(.bold))
                .foregroundStyle(ink)
                .frame(width: 40, height: 40)
                .background(fill, in: Circle())
                .accessibilityHidden(true)
            Text(text).font(.body).foregroundStyle(DS.text)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
        }
        .accessibilityElement(children: .combine)
    }

    private var icon: String {
        switch tone { case .up: return "arrow.up"; case .down: return "arrow.down"; case .info: return "lightbulb" }
    }
    private var fill: Color {
        switch tone { case .up: return DS.positiveSoft; case .down: return DS.negativeSoft; case .info: return DS.accentSoft }
    }
    private var ink: Color {
        switch tone { case .up: return DS.positiveInk; case .down: return DS.negativeInk; case .info: return DS.accent }
    }
}

/// A search term with where the app shows up, as used on the app screen and Searches.
struct SearchLine: View {
    let keyword: TrackedKeyword
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(keyword.term).font(.body.weight(.semibold)).foregroundStyle(DS.text)
                    .lineLimit(2)
                HStack(spacing: 8) {
                    Text(keyword.lastChecked == nil ? "Not checked yet" : RankWords.place(keyword.currentPosition))
                        .font(.subheadline).foregroundStyle(DS.textSecondary)
                        .lineLimit(1).minimumScaleFactor(0.85)
                    ChangeChip(delta: keyword.change)
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            RankPill(position: keyword.currentPosition)
        }
        .frame(minHeight: 60)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Row that leads somewhere: icon, title, one line of explanation, chevron.
struct LinkRow: View {
    let title: String
    var subtitle: String?
    let systemImage: String
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(DS.accent)
                .frame(width: 36, height: 36)
                .background(DS.accentSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold)).foregroundStyle(DS.text)
                if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(DS.textSecondary) }
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right").font(.subheadline.weight(.bold)).foregroundStyle(DS.textTertiary)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 56)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// "See all … ›" style text button with a full-size hit area.
struct MoreLink: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                Image(systemName: "chevron.right").font(.subheadline.weight(.bold)).accessibilityHidden(true)
            }
            .font(.body.weight(.semibold))
            .foregroundStyle(DS.accent)
            .frame(maxWidth: .infinity, minHeight: DS.minTouch, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

extension View {
    /// Content column used by every simplified screen.
    func screenColumn(maxWidth: CGFloat = 760) -> some View {
        padding(.horizontal, DS.gutter + 4)
            .padding(.vertical, DS.gutter)
            .frame(maxWidth: maxWidth)
            .frame(maxWidth: .infinity)
    }
}
