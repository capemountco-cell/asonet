import SwiftUI
import ASOKit
#if os(iOS)
import UIKit
#else
import AppKit
#endif

// MARK: - Tokens

/// Design tokens. Light-first analytics look (white cards on a cool grey
/// canvas, one confident blue) that adapts to dark mode.
enum DS {
    static let accent = Color.accentColor
    // Surfaces follow the dark theme chosen in Settings (black, charcoal or graphite).
    static let canvas = Color(light: 0xF6F7F9, surface: \.canvas)
    static let card = Color(light: 0xFFFFFF, surface: \.card)
    static let cardRaised = Color(light: 0xF1F5F9, surface: \.raised)
    static let border = Color(light: 0xE2E8F0, surface: \.border)
    static let text = Color(light: 0x0F172A, dark: 0xF1F4F9)
    static let textSecondary = Color(light: 0x475569, dark: 0xA9B3C4)
    static let textTertiary = Color(light: 0x64748B, dark: 0x8A94A6)
    static let positive = Color(light: 0x15803D, dark: 0x4ADE80)
    static let negative = Color(light: 0xB91C1C, dark: 0xF87171)
    static let warning = Color(light: 0xB45309, dark: 0xFBBF24)
    static let gold = Color(light: 0xF2B300, dark: 0xFACC15)
    /// Text on a filled accent button: white in light mode, near-black on the lighter dark-mode blue.
    static let onAccent = Color(light: 0xFFFFFF, dark: 0x0B1220)
    /// Badge fills: green for good news, grey for neutral.
    static let positiveSoft = Color(light: 0xDCFCE7, dark: 0x14532D)
    static let positiveInk = Color(light: 0x14532D, dark: 0xDCFCE7)
    static let negativeSoft = Color(light: 0xFEE2E2, dark: 0x7F1D1D)
    static let negativeInk = Color(light: 0x7F1D1D, dark: 0xFEE2E2)
    static let neutralSoft = Color(light: 0xEEF2F6, surface: \.border)
    static let accentSoft = Color(light: 0xDBEAFE, dark: 0x1E3A8A)
    /// The category line on rank charts (solid orange); overall is the accent, dashed.
    static let categoryLine = Color(light: 0xC2410C, dark: 0xFB923C)

    /// Series colours for multi-line charts (accent first).
    static let series: [Color] = [
        .accentColor, Color(light: 0xC2410C, dark: 0xFB923C), Color(light: 0x8B5CF6, dark: 0xA78BFA),
        Color(light: 0x0EA5A4, dark: 0x2DD4BF), Color(light: 0xE11D74, dark: 0xF472B6),
    ]

    static let radius: CGFloat = 18
    static let smallRadius: CGFloat = 10
    static let minTouch: CGFloat = 44
    static let gutter: CGFloat = 16

    /// Good (green) to bad (red). `inverted` for difficulty, where low is good.
    static func scoreColor(_ value: Int, inverted: Bool = false) -> Color {
        let v = inverted ? 100 - value : value
        switch v {
        case 67...: return positive
        case 34..<67: return warning
        default: return negative
        }
    }

    static func rankColor(_ position: Int?) -> Color {
        guard let p = position else { return textTertiary }
        switch p {
        case 1...3: return positive
        case 4...10: return accent
        case 11...50: return warning
        default: return textSecondary
        }
    }

    static var isMac: Bool {
        #if os(macOS)
        true
        #else
        false
        #endif
    }
}

// MARK: - Appearance

/// Light, dark or follow the device. Stored in Settings.
enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// The three dark looks: almost black, charcoal and grey.
enum DarkTheme: String, CaseIterable, Identifiable {
    case black, charcoal, graphite
    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    struct Palette { let canvas, card, raised, border: UInt32 }

    var palette: Palette {
        switch self {
        case .black: Palette(canvas: 0x0A0A0A, card: 0x161616, raised: 0x1F1F1F, border: 0x2A2A2A)
        case .charcoal: Palette(canvas: 0x141517, card: 0x1C1D20, raised: 0x242529, border: 0x303236)
        case .graphite: Palette(canvas: 0x202226, card: 0x2A2D32, raised: 0x33363C, border: 0x42464D)
        }
    }

    /// Read by the dynamic surface colours each time they draw. The app root
    /// re-renders (by id) when this changes so every colour picks it up.
    nonisolated(unsafe) static var current: DarkTheme = .black
}

extension Color {
    /// A surface colour: fixed in light mode, from the chosen dark theme in dark mode.
    init(light: UInt32, surface: KeyPath<DarkTheme.Palette, UInt32>) {
        #if os(iOS)
        self.init(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? DarkTheme.current.palette[keyPath: surface] : light)
        })
        #else
        self.init(nsColor: NSColor(name: nil) { appearance in
            NSColor(hex: appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? DarkTheme.current.palette[keyPath: surface] : light)
        })
        #endif
    }

    /// A fixed sRGB colour.
    init(hex: UInt32) { self.init(light: hex, dark: hex) }

    /// Adaptive colour from two sRGB hex values.
    init(light: UInt32, dark: UInt32) {
        #if os(iOS)
        self.init(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
        #else
        self.init(nsColor: NSColor(name: nil) { appearance in
            NSColor(hex: appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light)
        })
        #endif
    }
}

#if os(iOS)
extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
#else
extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
#endif

// MARK: - Platform helpers

enum Platform {
    static func copy(_ text: String) {
        #if os(iOS)
        UIPasteboard.general.string = text
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }

    static var deviceName: String { DS.isMac ? "Mac" : "iPhone" }
}

extension View {
    /// Inline navigation title on iOS; no-op on macOS.
    @ViewBuilder func inlineTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    @ViewBuilder func largeTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.large)
        #else
        self
        #endif
    }

    /// Plain-text entry: no autocapitalisation or autocorrect.
    @ViewBuilder func plainTextEntry() -> some View {
        #if os(iOS)
        textInputAutocapitalization(.never).autocorrectionDisabled()
        #else
        autocorrectionDisabled()
        #endif
    }

    @ViewBuilder func wordsCapitalized() -> some View {
        #if os(iOS)
        textInputAutocapitalization(.words)
        #else
        self
        #endif
    }

    /// The grouped list look on each platform.
    @ViewBuilder func groupedList() -> some View {
        #if os(iOS)
        listStyle(.insetGrouped)
        #else
        listStyle(.inset(alternatesRowBackgrounds: false))
        #endif
    }

    /// Sheets get a sensible size on macOS.
    @ViewBuilder func sheetFrame(width: CGFloat = 560, height: CGFloat = 640) -> some View {
        #if os(macOS)
        frame(minWidth: width, idealWidth: width, minHeight: height, idealHeight: height)
            .modifier(DismissOnOutsideClick())
        #else
        presentationDragIndicator(.visible)
        #endif
    }

    func card(padding: CGFloat = DS.gutter) -> some View {
        modifier(CardModifier(padding: padding))
    }

    func canvasBackground() -> some View {
        background(DS.canvas.ignoresSafeArea())
    }
}

#if os(macOS)
/// Mac sheets normally ignore clicks on the window behind them. This closes the
/// sheet when the window behind it is clicked, as on iPad and the web.
struct DismissOnOutsideClick: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    @State private var box = Box()

    final class Box {
        weak var window: NSWindow?
        var monitor: Any?
    }

    func body(content: Content) -> some View {
        content
            .background(WindowReader { box.window = $0 })
            .onAppear {
                guard box.monitor == nil else { return }
                let box = self.box
                let dismiss = self.dismiss
                box.monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
                    guard let sheet = box.window, let parent = sheet.sheetParent,
                          event.window === parent, sheet.attachedSheet == nil else { return event }
                    dismiss()
                    return nil
                }
            }
            .onDisappear {
                if let m = box.monitor { NSEvent.removeMonitor(m) }
                box.monitor = nil
            }
    }
}

/// Reports the window a view is in.
private struct WindowReader: NSViewRepresentable {
    let onWindow: (NSWindow?) -> Void
    func makeNSView(context: Context) -> NSView {
        let view = ReaderView()
        view.onWindow = onWindow
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {}

    final class ReaderView: NSView {
        var onWindow: ((NSWindow?) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            onWindow?(window)
        }
    }
}
#endif

struct CardModifier: ViewModifier {
    var padding: CGFloat
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DS.card, in: RoundedRectangle(cornerRadius: DS.radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: DS.radius, style: .continuous).strokeBorder(DS.border, lineWidth: 1))
            .shadow(color: .black.opacity(scheme == .dark ? 0 : 0.04), radius: 6, y: 2)
    }
}

// MARK: - Text styles

extension Font {
    static let dsKPI = Font.system(.title, design: .rounded).weight(.bold)
    static let dsMetric = Font.system(.title3, design: .rounded).weight(.semibold)
    static let dsSection = Font.headline
    static let dsLabel = Font.caption.weight(.semibold)
}

/// Small uppercase-free section label, Appfigures-style.
struct SectionTitle<Trailing: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var trailing: Trailing

    init(_ title: String, subtitle: String? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.dsSection).foregroundStyle(DS.text)
                if let subtitle { Text(subtitle).font(.footnote).foregroundStyle(DS.textSecondary) }
            }
            Spacer(minLength: 8)
            trailing
        }
    }
}

extension SectionTitle where Trailing == EmptyView {
    init(_ title: String, subtitle: String? = nil) {
        self.init(title, subtitle: subtitle) { EmptyView() }
    }
}

// MARK: - Data display

/// KPI tile: label, big number, optional delta and footnote.
struct KPITile: View {
    let label: String
    let value: String
    var delta: Int?
    var deltaSuffix: String = ""
    var footnote: String?
    var systemImage: String?
    var tint: Color = DS.accent

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage).font(.caption.weight(.semibold)).foregroundStyle(tint)
                }
                Text(label).font(.dsLabel).foregroundStyle(DS.textSecondary).lineLimit(1)
            }
            Text(value).font(.dsKPI).foregroundStyle(DS.text).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            HStack(spacing: 6) {
                if let delta { DeltaBadge(delta: delta, suffix: deltaSuffix) }
                if let footnote { Text(footnote).font(.caption).foregroundStyle(DS.textTertiary).lineLimit(1) }
            }
            .frame(minHeight: 18)
        }
        .card(padding: 14)
        .accessibilityElement(children: .combine)
    }
}

/// Green up / red down change chip. Positive = improvement.
struct DeltaBadge: View {
    let delta: Int
    var suffix: String = ""
    var body: some View {
        let up = delta > 0
        let color = delta == 0 ? DS.textTertiary : (up ? DS.positive : DS.negative)
        HStack(spacing: 2) {
            Image(systemName: delta == 0 ? "minus" : (up ? "arrow.up" : "arrow.down")).font(.system(size: 9, weight: .heavy))
            if delta != 0 { Text("\(abs(delta))\(suffix)").font(.caption.weight(.semibold)).monospacedDigit() }
        }
        .foregroundStyle(color)
        .lineLimit(1)
        .padding(.horizontal, 6).padding(.vertical, 2)
        .background(color.opacity(0.12), in: Capsule())
        .fixedSize()
        .accessibilityLabel(delta == 0 ? "No change" : "\(up ? "Up" : "Down") \(abs(delta))")
    }
}

/// Rank pill coloured by tier.
struct RankBadge: View {
    let position: Int?
    var large = false
    var body: some View {
        let color = DS.rankColor(position)
        Text(position.map { "#\($0)" } ?? "—")
            .font(large ? .title2.weight(.bold) : .subheadline.weight(.semibold))
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(position == nil ? DS.textTertiary : color)
            .padding(.horizontal, large ? 12 : 8).padding(.vertical, large ? 6 : 3)
            .background(color.opacity(position == nil ? 0.08 : 0.12), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .accessibilityLabel(position.map { "Rank \($0)" } ?? "Not ranked")
    }
}

/// Horizontal 0–100 meter with value.
struct ScoreBar: View {
    let label: String
    let value: Int?
    var inverted = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label).font(.subheadline).foregroundStyle(DS.textSecondary)
                Spacer()
                Text(value.map(String.init) ?? "—").font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(DS.text)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(DS.border)
                    if let value {
                        Capsule().fill(DS.scoreColor(value, inverted: inverted))
                            .frame(width: max(4, geo.size.width * CGFloat(value) / 100))
                    }
                }
            }
            .frame(height: 6)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) \(value.map(String.init) ?? "unknown") out of 100")
    }
}

/// Compact numeric cell for tables, coloured by score.
struct ScoreCell: View {
    let value: Int?
    var inverted = false
    var body: some View {
        Text(value.map(String.init) ?? "—")
            .font(.subheadline.weight(.medium)).monospacedDigit()
            .foregroundStyle(value.map { DS.scoreColor($0, inverted: inverted) } ?? DS.textTertiary)
    }
}

/// Ring gauge for headline scores.
struct ScoreRing: View {
    let label: String
    let value: Int
    var inverted = false
    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle().stroke(DS.border, lineWidth: 8)
                Circle().trim(from: 0, to: CGFloat(value) / 100)
                    .stroke(DS.scoreColor(value, inverted: inverted), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(value)").font(.title2.weight(.bold)).monospacedDigit().foregroundStyle(DS.text)
            }
            .frame(width: 76, height: 76)
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(DS.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) \(value) out of 100")
    }
}

struct AppIcon: View {
    let url: URL?
    var size: CGFloat = 44
    var body: some View {
        AsyncImage(url: url) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                ZStack {
                    DS.cardRaised
                    Image(systemName: "app.dashed").font(.system(size: size * 0.4)).foregroundStyle(DS.textTertiary)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous).strokeBorder(DS.border, lineWidth: 0.5))
        .accessibilityHidden(true)
    }
}

struct StarRating: View {
    let rating: Double
    var size: CGFloat = 11
    var body: some View {
        HStack(spacing: 1) {
            ForEach(0..<5, id: \.self) { i in
                let fill = rating - Double(i)
                Image(systemName: fill >= 0.75 ? "star.fill" : fill >= 0.25 ? "star.leadinghalf.filled" : "star")
                    .font(.system(size: size, weight: .semibold))
            }
        }
        .foregroundStyle(DS.gold)
        .accessibilityLabel(String(format: "%.1f stars", rating))
    }
}

/// Tiny trend line for list rows.
struct Sparkline: View {
    let values: [Double]
    var color: Color = DS.accent
    var body: some View {
        GeometryReader { geo in
            if values.count >= 2, let lo = values.min(), let hi = values.max() {
                let span = max(hi - lo, 0.0001)
                Path { p in
                    for (i, v) in values.enumerated() {
                        let x = geo.size.width * CGFloat(i) / CGFloat(values.count - 1)
                        let y = geo.size.height * (1 - CGFloat((v - lo) / span))
                        if i == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
                    }
                }
                .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            } else {
                Path { p in
                    p.move(to: CGPoint(x: 0, y: geo.size.height / 2))
                    p.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height / 2))
                }
                .stroke(DS.border, style: StrokeStyle(lineWidth: 2, dash: [3, 3]))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Controls

/// Pill-shaped filter menu (country, app, category…).
struct FilterPill<Content: View>: View {
    let title: String
    var systemImage: String?
    @ViewBuilder var content: Content
    var body: some View {
        Menu {
            content
        } label: {
            HStack(spacing: 6) {
                if let systemImage { Image(systemName: systemImage).font(.footnote.weight(.semibold)) }
                Text(title).font(.subheadline.weight(.medium)).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundStyle(DS.textTertiary)
            }
            .foregroundStyle(DS.text)
            .padding(.horizontal, 14)
            .frame(minHeight: DS.minTouch)
            .background(DS.card, in: Capsule())
            .overlay(Capsule().strokeBorder(DS.border))
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .fixedSize()
    }
}

struct CountryPicker: View {
    @Binding var country: String
    @State private var choosing = false
    var body: some View {
        let current = Storefront.forCode(country)
        Button { choosing = true } label: {
            HStack(spacing: 6) {
                Text("\(current.flag) \(current.name)")
                Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundStyle(DS.textTertiary)
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(DS.text)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(DS.card, in: Capsule())
            .overlay(Capsule().strokeBorder(DS.border))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel("Country, \(current.name)")
        .accessibilityHint("Opens the list of App Store countries")
        .accessibilityIdentifier("countryPicker")
        .sheet(isPresented: $choosing) {
            NavigationStack {
                CountryList(country: $country)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { choosing = false } } }
            }
            .sheetFrame(width: 420, height: 620)
        }
    }
}

/// Every App Store country, searchable by name or code. Picking one closes the list.
struct CountryList: View {
    @Binding var country: String
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    static func matches(_ query: String) -> [Storefront] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return Storefront.all }
        return Storefront.all.filter {
            $0.code.caseInsensitiveCompare(q) == .orderedSame
                || $0.name.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    var body: some View {
        let current = Storefront.forCode(country)
        List {
            if query.isEmpty {
                Section("Selected") { row(current) }
            }
            Section {
                ForEach(Self.matches(query)) { row($0) }
            } header: {
                Text(query.isEmpty ? "All \(Storefront.all.count) countries" : "Matches")
            } footer: {
                if Self.matches(query).isEmpty { Text("No App Store country matches “\(query)”.") }
            }
        }
        .searchable(text: $query, prompt: "Search countries")
        .navigationTitle("Country")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func row(_ s: Storefront) -> some View {
        Button {
            country = s.code
            dismiss()
        } label: {
            HStack(spacing: 12) {
                Text(s.flag).font(.title3).accessibilityHidden(true)
                Text(s.name).foregroundStyle(DS.text)
                Spacer()
                if s.code == country {
                    Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(DS.accent)
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(s.code == country ? .isSelected : [])
    }
}

/// Selectable chip used in horizontal scrollers.
struct Chip: View {
    let title: String
    var systemImage: String?
    var isSelected = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let systemImage { Image(systemName: systemImage).font(.caption.weight(.bold)) }
                Text(title).font(.subheadline.weight(.medium)).lineLimit(1)
            }
            .foregroundStyle(isSelected ? DS.onAccent : DS.text)
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .background(isSelected ? DS.accent : DS.card, in: Capsule())
            .overlay(Capsule().strokeBorder(isSelected ? Color.clear : DS.border))
            .contentShape(Capsule())
            .padding(.vertical, 4) // 44pt hit area
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Primary filled button, full width by default.
struct PrimaryButtonStyle: ButtonStyle {
    var fullWidth = true
    var prominent = true
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(prominent ? DS.onAccent : DS.accent)
            .padding(.horizontal, 18)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: 50)
            .background(prominent ? DS.accent : DS.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
    static var secondaryTinted: PrimaryButtonStyle { PrimaryButtonStyle(prominent: false) }
    static func primary(fullWidth: Bool) -> PrimaryButtonStyle { PrimaryButtonStyle(fullWidth: fullWidth) }
    static func secondaryTinted(fullWidth: Bool) -> PrimaryButtonStyle { PrimaryButtonStyle(fullWidth: fullWidth, prominent: false) }
}

/// Search-style text field that looks right on both platforms.
struct SearchField: View {
    let placeholder: String
    @Binding var text: String
    var identifier: String?
    var onSubmit: () -> Void = {}
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(DS.textTertiary)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .plainTextEntry()
                .submitLabel(.search)
                .onSubmit(onSubmit)
                .accessibilityIdentifier(identifier ?? placeholder)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(DS.textTertiary)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear")
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 48)
        .background(DS.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DS.border))
    }
}

struct ErrorNote: View {
    let message: String
    var retry: (() -> Void)?
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(DS.warning)
            Text(message).font(.subheadline).foregroundStyle(DS.text).frame(maxWidth: .infinity, alignment: .leading)
            if let retry {
                Button("Retry", action: retry).font(.subheadline.weight(.semibold)).frame(minHeight: DS.minTouch)
            }
        }
        .card(padding: 12)
    }
}

/// Wrapping layout for chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 360
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > width, x > 0 { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: width, height: y + rowHeight)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// Brand mark used in onboarding and the Mac sidebar.
struct BrandMark: View {
    var size: CGFloat = 32
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .fill(LinearGradient(colors: [Color(light: 0x4078FF, dark: 0x4078FF), Color(light: 0x1634C4, dark: 0x1634C4)], startPoint: .topLeading, endPoint: .bottomTrailing))
            Image(systemName: "chart.line.uptrend.xyaxis").font(.system(size: size * 0.5, weight: .bold)).foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

extension Int {
    var compact: String { formatted(.number.notation(.compactName)) }
}

extension Date {
    var relative: String { formatted(.relative(presentation: .named)) }
}

/// A date domain for daily charts: at least the last week, ending today, so a
/// single check still shows as a day rather than hours.
enum ChartDays {
    static func domain(_ dates: [Date], minimumDays: Int = 7) -> ClosedRange<Date> {
        let cal = Calendar.current
        let end = cal.date(byAdding: .hour, value: 12, to: cal.startOfDay(for: Date())) ?? Date()
        let floor = cal.date(byAdding: .day, value: -(minimumDays - 1), to: cal.startOfDay(for: Date())) ?? end
        let start = min(dates.min().map { cal.startOfDay(for: $0) } ?? floor, floor)
        return start...max(end, dates.max() ?? end)
    }
}
