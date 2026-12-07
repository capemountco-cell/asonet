import SwiftUI

/// Design tokens matched to the reference (Orbit / "Omegle" Lovable project):
/// pure-black canvas, white-on-black glass panels with hairline borders,
/// pill buttons, tracked uppercase eyebrows and a slow blue/violet/cyan aurora.
enum Theme {
    // Aurora accents (oklch 0.72 0.18 260 / 0.78 0.16 320 / 0.82 0.14 200)
    static let accent = Color(red: 0.42, green: 0.55, blue: 1.0)
    static let accent2 = Color(red: 0.84, green: 0.55, blue: 0.95)
    static let accent3 = Color(red: 0.31, green: 0.84, blue: 0.90)

    static let background = Color.black
    static let surface = Color.white.opacity(0.05)
    static let surfaceRaised = Color.white.opacity(0.08)
    static let hairline = Color.white.opacity(0.10)
    static let textPrimary = Color.white
    static let textSecondary = Color.white.opacity(0.62)
    static let textTertiary = Color.white.opacity(0.45)

    static let positive = Color(red: 0.20, green: 0.83, blue: 0.60)
    static let negative = Color(red: 0.97, green: 0.44, blue: 0.44)
    static let warning = Color(red: 0.98, green: 0.75, blue: 0.30)

    static let panelRadius: CGFloat = 24
    static let rowRadius: CGFloat = 18
    static let minTouch: CGFloat = 44
    static let pagePadding: CGFloat = 20

    static func scoreColor(_ value: Int, inverted: Bool = false) -> Color {
        let v = inverted ? 100 - value : value
        switch v {
        case 67...: return positive
        case 34..<67: return warning
        default: return negative
        }
    }
}

// MARK: - Typography

extension Font {
    static let asoHero = Font.system(size: 40, weight: .semibold, design: .default)
    static let asoTitle = Font.system(size: 32, weight: .semibold)
    static let asoTitle2 = Font.system(size: 22, weight: .semibold)
    static let asoHeadline = Font.system(size: 17, weight: .semibold)
    static let asoBody = Font.system(size: 15, weight: .regular)
    static let asoBodyMedium = Font.system(size: 15, weight: .medium)
    static let asoCaption = Font.system(size: 13, weight: .regular)
    static let asoEyebrow = Font.system(size: 11, weight: .semibold)
    static let asoNumber = Font.system(size: 34, weight: .semibold, design: .rounded)
}

/// Small uppercase tracked label ("PREFERENCES", "ANONYMOUS · 18+").
struct Eyebrow: View {
    let text: String
    var color: Color = Theme.textTertiary
    init(_ text: String, color: Color = Theme.textTertiary) { self.text = text; self.color = color }
    var body: some View {
        Text(text.uppercased())
            .font(.asoEyebrow)
            .kerning(2.2)
            .foregroundStyle(color)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Page header used on every root screen: eyebrow, large title, optional subtitle.
struct PageHeader<Trailing: View>: View {
    let eyebrow: String
    let title: String
    var subtitle: String?
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Eyebrow(eyebrow)
                Text(title)
                    .font(.asoTitle)
                    .tracking(-0.6)
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle {
                    Text(subtitle).font(.asoBody).foregroundStyle(Theme.textSecondary)
                }
            }
            Spacer(minLength: 0)
            trailing()
        }
        .padding(.top, 8)
    }
}

extension PageHeader where Trailing == EmptyView {
    init(eyebrow: String, title: String, subtitle: String? = nil) {
        self.eyebrow = eyebrow; self.title = title; self.subtitle = subtitle; self.trailing = { EmptyView() }
    }
}

// MARK: - Surfaces

struct GlassPanel: ViewModifier {
    var padding: CGFloat = 20
    var radius: CGFloat = Theme.panelRadius
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Theme.surface)
                    .background(.ultraThinMaterial.opacity(0.35), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            )
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
            .shadow(color: .black.opacity(0.35), radius: 20, y: 8)
    }
}

extension View {
    func glassPanel(padding: CGFloat = 20, radius: CGFloat = Theme.panelRadius) -> some View {
        modifier(GlassPanel(padding: padding, radius: radius))
    }

    /// Dark canvas with the ambient aurora behind the content.
    func asoBackground(aurora: Bool = true) -> some View {
        background {
            ZStack {
                Theme.background
                if aurora { AuroraBackdrop().opacity(0.55) }
            }
            .ignoresSafeArea()
        }
    }
}

/// Ambient aurora: three large blurred blobs drifting slowly.
struct AuroraBackdrop: View {
    @State private var drift = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let s = max(geo.size.width, geo.size.height)
            ZStack {
                Circle().fill(Theme.accent).frame(width: s * 0.55).blur(radius: 110).opacity(0.45)
                    .offset(x: -geo.size.width * 0.35 + (drift ? 20 : 0), y: -geo.size.height * 0.35 + (drift ? -24 : 0))
                Circle().fill(Theme.accent2).frame(width: s * 0.6).blur(radius: 120).opacity(0.32)
                    .offset(x: geo.size.width * 0.35 + (drift ? -18 : 0), y: geo.size.height * 0.38 + (drift ? 20 : 0))
                Circle().fill(Theme.accent3).frame(width: s * 0.4).blur(radius: 130).opacity(0.16)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 12).repeatForever(autoreverses: true)) { drift = true }
        }
    }
}

// MARK: - Buttons

struct PillButtonStyle: ButtonStyle {
    enum Variant { case primary, secondary, ghost, danger }
    enum Size { case small, medium, large
        var height: CGFloat { self == .small ? 44 : self == .medium ? 50 : 56 }
        var font: Font { self == .large ? .system(size: 17, weight: .semibold) : .system(size: 15, weight: .semibold) }
        var hPad: CGFloat { self == .small ? 16 : self == .medium ? 22 : 28 }
    }
    var variant: Variant = .primary
    var size: Size = .large
    var fullWidth = true
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(size.font)
            .tracking(-0.2)
            .lineLimit(1)
            .padding(.horizontal, size.hPad)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: size.height)
            .foregroundStyle(foreground)
            .background(background, in: Capsule())
            .overlay(Capsule().strokeBorder(variant == .secondary ? Theme.hairline : .clear, lineWidth: 1))
            .shadow(color: variant == .primary && isEnabled ? .white.opacity(0.25) : .clear, radius: 20, y: 10)
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: configuration.isPressed)
            .contentShape(Capsule())
    }

    private var foreground: Color {
        switch variant {
        case .primary: return .black
        case .secondary, .danger: return .white
        case .ghost: return Theme.textSecondary
        }
    }

    private var background: Color {
        switch variant {
        case .primary: return .white
        case .secondary: return Theme.surfaceRaised
        case .ghost: return .clear
        case .danger: return Theme.negative.opacity(0.9)
        }
    }
}

extension ButtonStyle where Self == PillButtonStyle {
    static var pill: PillButtonStyle { PillButtonStyle() }
    static func pill(_ variant: PillButtonStyle.Variant, size: PillButtonStyle.Size = .large, fullWidth: Bool = true) -> PillButtonStyle {
        PillButtonStyle(variant: variant, size: size, fullWidth: fullWidth)
    }
}

/// Round 44pt glass icon button (close chips, settings, add).
struct CircleIconButton: View {
    let systemName: String
    let label: String
    var size: CGFloat = 44
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: size, height: size)
                .background(Theme.surfaceRaised, in: Circle())
                .overlay(Circle().strokeBorder(Theme.hairline))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Selectable pill chip (FilterChips). 44pt tall for comfortable tapping.
struct Chip: View {
    let title: String
    var systemImage: String?
    let isSelected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage { Image(systemName: systemImage).font(.system(size: 13, weight: .semibold)) }
                Text(title).font(.system(size: 15, weight: .medium)).tracking(-0.2).lineLimit(1)
            }
            .padding(.horizontal, 18)
            .frame(minHeight: 44)
            .foregroundStyle(isSelected ? Color.black : Color.white.opacity(0.78))
            .background(isSelected ? Color.white : Color.white.opacity(0.04), in: Capsule())
            .overlay(Capsule().strokeBorder(isSelected ? Color.white : Theme.hairline))
            .shadow(color: isSelected ? .white.opacity(0.3) : .clear, radius: 10, y: 6)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .animation(.easeOut(duration: 0.18), value: isSelected)
    }
}

/// A horizontally scrolling row of chips.
struct ChipRow<Item: Hashable>: View {
    let items: [Item]
    let title: (Item) -> String
    let selection: Item
    let onSelect: (Item) -> Void
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(items, id: \.self) { item in
                    Chip(title: title(item), isSelected: item == selection) { onSelect(item) }
                }
            }
            .padding(.horizontal, Theme.pagePadding)
        }
        .padding(.horizontal, -Theme.pagePadding)
    }
}

/// Glass text field, 56pt tall.
struct GlassField: View {
    let placeholder: String
    @Binding var text: String
    var systemImage: String?
    var submitLabel: SubmitLabel = .done
    var identifier: String = ""
    var onSubmit: () -> Void = {}

    var body: some View {
        HStack(spacing: 10) {
            if let systemImage {
                Image(systemName: systemImage).foregroundStyle(Theme.textTertiary).font(.system(size: 16, weight: .medium))
            }
            TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(Theme.textTertiary))
                .font(.system(size: 17))
                .foregroundStyle(.white)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(submitLabel)
                .onSubmit(onSubmit)
                .accessibilityIdentifier(identifier)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.textTertiary).font(.system(size: 18))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear")
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, text.isEmpty ? 20 : 6)
        .frame(minHeight: 56)
        .background(Color.white.opacity(0.05), in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.hairline))
    }
}

/// Fixed bottom action bar with blurred black background (FilterSetup footer).
struct BottomBar<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(spacing: 10) { content() }
            .padding(.horizontal, Theme.pagePadding)
            .padding(.top, 14)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity)
            .background(.ultraThinMaterial.opacity(0.9))
            .background(Color.black.opacity(0.7))
            .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1) }
    }
}

// MARK: - Data display

/// App icon with rounded-rect mask and graceful placeholder.
struct AppIconView: View {
    let url: URL?
    var size: CGFloat = 56
    var body: some View {
        AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.2))) { phase in
            switch phase {
            case let .success(image): image.resizable().scaledToFill()
            default:
                ZStack {
                    Theme.surfaceRaised
                    Image(systemName: "app.dashed").foregroundStyle(Theme.textTertiary).font(.system(size: size * 0.4))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous).strokeBorder(Theme.hairline))
        .accessibilityHidden(true)
    }
}

/// Rank pill: "#4", or "—" when not ranked in the top 200.
struct RankBadge: View {
    let position: Int?
    var large = false
    var body: some View {
        Text(position.map { "#\($0)" } ?? "—")
            .font(.system(size: large ? 20 : 15, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(color)
            .padding(.horizontal, large ? 14 : 10)
            .frame(minWidth: large ? 64 : 52, minHeight: large ? 40 : 32)
            .background(color.opacity(0.14), in: Capsule())
            .accessibilityLabel(position.map { "Rank \($0)" } ?? "Not ranked")
    }
    private var color: Color {
        guard let p = position else { return Theme.textTertiary }
        if p <= 10 { return Theme.positive }
        if p <= 50 { return Theme.warning }
        return .white.opacity(0.8)
    }
}

/// Up/down movement since the previous check.
struct ChangeIndicator: View {
    let change: Int?
    var body: some View {
        if let change, change != 0 {
            HStack(spacing: 2) {
                Image(systemName: change > 0 ? "arrow.up" : "arrow.down").font(.system(size: 11, weight: .bold))
                Text("\(abs(change))").font(.system(size: 13, weight: .semibold, design: .rounded)).monospacedDigit()
            }
            .foregroundStyle(change > 0 ? Theme.positive : Theme.negative)
            .accessibilityLabel(change > 0 ? "Up \(change)" : "Down \(abs(change))")
        } else {
            Text("·").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.textTertiary).accessibilityLabel("No change")
        }
    }
}

/// Horizontal 0–100 meter with label.
struct ScoreMeter: View {
    let title: String
    let value: Int?
    var inverted = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Eyebrow(title)
                Spacer()
                Text(value.map(String.init) ?? "–")
                    .font(.system(size: 17, weight: .semibold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(.white)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.08))
                    Capsule().fill(value.map { Theme.scoreColor($0, inverted: inverted) } ?? .clear)
                        .frame(width: geo.size.width * CGFloat(min(max(value ?? 0, 0), 100)) / 100)
                }
            }
            .frame(height: 6)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) \(value.map(String.init) ?? "not scored") out of 100")
    }
}

/// Large stat used in summary panels.
struct StatBlock: View {
    let value: String
    let label: String
    var tint: Color = .white
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.asoNumber).monospacedDigit().foregroundStyle(tint).minimumScaleFactor(0.6).lineLimit(1)
            Text(label).font(.asoCaption).foregroundStyle(Theme.textSecondary).lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct StarRating: View {
    let rating: Double
    var size: CGFloat = 12
    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<5, id: \.self) { i in
                let fill = rating - Double(i)
                Image(systemName: fill >= 0.75 ? "star.fill" : fill >= 0.25 ? "star.leadinghalf.filled" : "star")
                    .font(.system(size: size))
            }
        }
        .foregroundStyle(Theme.warning)
        .accessibilityLabel(String(format: "%.1f stars", rating))
    }
}

/// Empty / error state panel with an optional action.
struct EmptyStatePanel: View {
    let systemImage: String
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: systemImage)
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(.white.opacity(0.8))
                .frame(width: 64, height: 64)
                .background(Theme.surfaceRaised, in: Circle())
            Text(title).font(.asoTitle2).foregroundStyle(.white).multilineTextAlignment(.center)
            Text(message).font(.asoBody).foregroundStyle(Theme.textSecondary).multilineTextAlignment(.center)
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(.pill(.primary, size: .medium)).padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .glassPanel(padding: 28)
    }
}

/// Inline error banner.
struct ErrorBanner: View {
    let message: String
    var retry: (() -> Void)?
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.warning)
            Text(message).font(.asoCaption).foregroundStyle(.white.opacity(0.9)).frame(maxWidth: .infinity, alignment: .leading)
            if let retry {
                Button("Retry", action: retry).buttonStyle(.pill(.secondary, size: .small, fullWidth: false))
            }
        }
        .glassPanel(padding: 14, radius: Theme.rowRadius)
    }
}

/// Wrapping layout for chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, maxX: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > width, x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            x += s.width + spacing; rowH = max(rowH, s.height); maxX = max(maxX, x - spacing)
        }
        return CGSize(width: min(maxX, width), height: y + rowH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing; rowH = max(rowH, s.height)
        }
    }
}

/// The ASO wordmark (white block with black condensed letters, like the reference logo).
struct ASOLogo: View {
    var height: CGFloat = 32
    var body: some View {
        Text("ASO")
            .font(.system(size: height * 0.72, weight: .black, design: .default).width(.condensed))
            .tracking(-0.5)
            .foregroundStyle(.black)
            .padding(.horizontal, height * 0.22)
            .frame(height: height)
            .background(Color.white)
            .accessibilityLabel("ASO")
    }
}
