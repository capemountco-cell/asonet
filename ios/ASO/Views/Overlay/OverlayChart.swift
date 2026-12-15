import SwiftUI
import Charts
import ASOKit

/// Any app, tracked or not, that can be drawn on an overlay chart.
struct OverlayApp: Identifiable, Hashable {
    let id: Int
    var name: String
    var iconURL: URL?
    var genreId: Int?

    init(id: Int, name: String, iconURL: URL? = nil, genreId: Int? = nil) {
        self.id = id; self.name = name; self.iconURL = iconURL; self.genreId = genreId
    }

    init(_ app: TrackedApp) {
        self.init(id: app.appId, name: app.name, iconURL: app.iconURL, genreId: app.genreId)
    }

    init(_ app: StoreApp) {
        self.init(id: app.id, name: app.name, iconURL: app.iconURL, genreId: app.genreId)
    }

    init(_ ref: CompetitorRef, genreId: Int?) {
        self.init(id: ref.id, name: ref.name, iconURL: ref.iconURL.flatMap(URL.init(string:)), genreId: genreId)
    }
}

/// One line on an overlay chart.
struct OverlaySeries: Identifiable, Hashable {
    let id: String
    var name: String
    var iconURL: URL?
    var points: [ChartPoint]
    /// Still loading.
    var pending = false
    var latest: Int? { points.last.map { Int($0.value.rounded()) } }
}

/// Colours for many lines. After ten, lines repeat the colours dashed.
enum SeriesPalette {
    static let colors: [Color] = [
        Color(light: 0x2563EB, dark: 0x60A5FA), Color(light: 0xE8711A, dark: 0xFB923C),
        Color(light: 0x0E9384, dark: 0x2DD4BF), Color(light: 0x8B5CF6, dark: 0xA78BFA),
        Color(light: 0xDB2777, dark: 0xF472B6), Color(light: 0x65A30D, dark: 0xA3E635),
        Color(light: 0xA16207, dark: 0xFACC15), Color(light: 0x0891B2, dark: 0x22D3EE),
        Color(light: 0xDC2626, dark: 0xF87171), Color(light: 0x475569, dark: 0xCBD5E1),
    ]
    static func color(_ i: Int) -> Color { colors[i % colors.count] }
    static func dash(_ i: Int) -> [CGFloat] { i >= colors.count ? [6, 4] : [] }
}

/// Many apps on one chart. In rank mode #1 is at the top and the scale is
/// logarithmic, so moves near the top read clearly next to moves at #150.
struct OverlayChart: View {
    let series: [OverlaySeries]
    var rank = true
    var height: CGFloat = 240

    static let rankTicks = [1, 5, 10, 25, 50, 100, 200]
    static func y(_ rank: Double) -> Double { -log10(max(rank, 1)) }
    static func rank(fromY y: Double) -> Int { Int(pow(10, -y).rounded()) }

    /// Ticks down to just past the worst rank shown (at least #10).
    static func ticks(maxRank: Double) -> [Int] {
        var out: [Int] = []
        for t in rankTicks {
            out.append(t)
            if Double(t) >= max(maxRank, 10) { break }
        }
        return out
    }

    var body: some View {
        let worst = series.flatMap(\.points).map(\.value).max() ?? 10
        let ticks = Self.ticks(maxRank: worst)
        let bottom = Self.y(Double(ticks.last ?? 10))
        Chart {
            ForEach(Array(series.enumerated()), id: \.element.id) { i, s in
                ForEach(s.points) { p in
                    LineMark(x: .value("Time", p.date),
                             y: .value("Rank", rank ? Self.y(p.value) : p.value),
                             series: .value("Line", s.id))
                        .foregroundStyle(SeriesPalette.color(i))
                        .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round, dash: SeriesPalette.dash(i)))
                        .interpolationMethod(.monotone)
                }
                if s.points.count == 1, let p = s.points.first {
                    PointMark(x: .value("Time", p.date), y: .value("Rank", rank ? Self.y(p.value) : p.value))
                        .foregroundStyle(SeriesPalette.color(i))
                }
            }
        }
        .chartYScale(domain: rank ? bottom...0.02 : 0...100)
        .chartYAxis {
            AxisMarks(position: .leading, values: rank ? ticks.map { Self.y(Double($0)) } : [0, 25, 50, 75, 100]) { v in
                AxisGridLine()
                AxisValueLabel {
                    if let d = v.as(Double.self) {
                        Text(rank ? "#\(Self.rank(fromY: d))" : "\(Int(d))").font(.caption2).monospacedDigit()
                    }
                }
            }
        }
        .chartLegend(.hidden)
        .frame(height: height)
        .accessibilityLabel(accessibilitySummary)
    }

    private var accessibilitySummary: String {
        series.map { s in "\(s.name): \(s.latest.map { rank ? "#\($0)" : "\($0)" } ?? "no data")" }.joined(separator: ", ")
    }
}

/// Coloured key under an overlay chart: dot, name and latest value.
struct OverlayLegend: View {
    let series: [OverlaySeries]
    var rank = true
    var onRemove: ((OverlaySeries) -> Void)?

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(Array(series.enumerated()), id: \.element.id) { i, s in
                HStack(spacing: 6) {
                    Capsule().fill(SeriesPalette.color(i)).frame(width: 14, height: 4)
                    Text(s.name).font(.footnote.weight(.medium)).foregroundStyle(DS.text).lineLimit(1)
                    if s.pending {
                        ProgressView().controlSize(.mini)
                            .accessibilityLabel("Loading")
                    } else {
                        Text(s.latest.map { rank ? "#\($0)" : "\($0)" } ?? "–")
                            .font(.footnote.weight(.semibold)).monospacedDigit().foregroundStyle(DS.textSecondary)
                    }
                    if let onRemove {
                        Button { onRemove(s) } label: {
                            Image(systemName: "xmark").font(.caption2.weight(.bold)).foregroundStyle(DS.textTertiary)
                                .frame(width: 28, height: 28)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(s.name)")
                    }
                }
                .padding(.leading, 10).padding(.trailing, onRemove == nil ? 10 : 2)
                .frame(minHeight: 32)
                .background(DS.cardRaised, in: Capsule())
            }
        }
    }
}

/// Google Trends search interest (0–100) as a soft area.
struct TrendsChart: View {
    let points: [KeywordServerClient.TrendPoint]
    var height: CGFloat = 120

    var body: some View {
        Chart(points, id: \.t) { p in
            AreaMark(x: .value("Week", p.date), y: .value("Interest", p.v))
                .foregroundStyle(DS.accent.opacity(0.14))
                .interpolationMethod(.monotone)
            LineMark(x: .value("Week", p.date), y: .value("Interest", p.v))
                .foregroundStyle(DS.accent)
                .interpolationMethod(.monotone)
        }
        .chartYScale(domain: 0...100)
        .chartYAxis {
            AxisMarks(position: .leading, values: [0.0, 50.0, 100.0]) { _ in AxisGridLine(); AxisValueLabel() }
        }
        .frame(height: height)
        .accessibilityLabel("Google Trends search interest")
    }
}

/// Small segmented control with 44pt targets that scrolls when it doesn't fit.
struct Segments<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(options.indices, id: \.self) { i in
                    let (value, title) = options[i]
                    let on = value == selection
                    Button { selection = value } label: {
                        Text(title).font(.subheadline.weight(on ? .semibold : .medium))
                            .foregroundStyle(on ? DS.text : DS.textSecondary)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 36)
                            .background(on ? DS.card : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(3)
            .background(DS.neutralSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .padding(.vertical, 1)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
