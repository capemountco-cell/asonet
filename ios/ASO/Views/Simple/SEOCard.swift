import SwiftUI
import ASOKit

/// App Store search data from DataForSEO (US store): keywords the app ranks for with their monthly
/// search volume, how many it ranks for by position, and the apps that share the most keywords.
struct SEOCard: View {
    @Environment(AppModel.self) private var model
    let appId: Int

    @State private var seo: AppSEO?
    @State private var names: [Int: StoreApp] = [:]
    @State private var error: AppSEOError?
    @State private var failed = false
    @State private var showAll = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle("App Store SEO", subtitle: subtitle) {
                Text("US").font(.caption.weight(.semibold)).foregroundStyle(DS.textSecondary)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(DS.neutralSoft, in: Capsule())
            }
            if let seo {
                content(seo)
            } else if error == .noCredit {
                Label {
                    Text("Keyword volumes, rankings and competitors from DataForSEO show here. They're paused until the DataForSEO account is topped up.")
                        .font(.subheadline).foregroundStyle(DS.textSecondary)
                } icon: {
                    Image(systemName: "pause.circle.fill").foregroundStyle(DS.warning)
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(DS.cardRaised, in: RoundedRectangle(cornerRadius: DS.smallRadius, style: .continuous))
                Button("Check again") { Task { await load() } }
                    .font(.subheadline.weight(.semibold)).frame(minHeight: DS.minTouch)
            } else if failed {
                ErrorNote(message: error?.errorDescription ?? "Couldn't load SEO data.") { Task { await load() } }
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 80)
            }
        }
        .card()
        .task(id: appId) { await load() }
    }

    private var subtitle: String {
        guard let at = seo?.at else { return "Search volume and keyword ranks from DataForSEO" }
        return "DataForSEO · updated \(at.formatted(date: .abbreviated, time: .omitted))"
    }

    @ViewBuilder private func content(_ seo: AppSEO) -> some View {
        if let m = seo.metrics {
            HStack(spacing: 10) {
                stat("Keywords", m.keywords.formatted())
                stat("In top 10", m.top10.formatted())
                stat("Search volume", m.searchVolume.compact)
            }
            PositionBands(metrics: m)
        }
        if seo.keywords.isEmpty {
            Text("DataForSEO hasn't seen this app rank for any keywords in the US App Store yet.")
                .font(.subheadline).foregroundStyle(DS.textSecondary)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Keyword").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Volume").frame(width: 70, alignment: .trailing)
                    Text("Rank").frame(width: 52, alignment: .trailing)
                }
                .font(.caption.weight(.semibold)).foregroundStyle(DS.textTertiary).padding(.bottom, 6)
                ForEach(showAll ? seo.keywords : Array(seo.keywords.prefix(8))) { k in
                    Divider()
                    HStack {
                        Text(k.keyword).font(.subheadline).foregroundStyle(DS.text).lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(k.volume.map { $0.compact } ?? "–").font(.subheadline.monospacedDigit())
                            .foregroundStyle(DS.textSecondary).frame(width: 70, alignment: .trailing)
                        Text(k.rank.map { "#\($0)" } ?? "–").font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle((k.rank ?? 99) <= 10 ? DS.positive : DS.text).frame(width: 52, alignment: .trailing)
                    }
                    .frame(minHeight: 40)
                }
            }
            if seo.keywords.count > 8 {
                Button(showAll ? "Show fewer" : "Show all \(seo.keywords.count) keywords") { withAnimation { showAll.toggle() } }
                    .font(.subheadline.weight(.semibold)).frame(minHeight: DS.minTouch)
            }
        }
        if !seo.competitors.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Competing for the same searches").font(.subheadline.weight(.semibold)).foregroundStyle(DS.text)
                ForEach(seo.competitors) { c in
                    HStack(spacing: 10) {
                        AppIcon(url: names[c.appId]?.iconURL, size: 32)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(names[c.appId]?.name ?? "App \(c.appId)").font(.subheadline).foregroundStyle(DS.text).lineLimit(1)
                            Text("\(c.sharedKeywords.formatted()) shared keywords").font(.caption).foregroundStyle(DS.textTertiary)
                        }
                        Spacer()
                        if let p = c.avgPosition {
                            Text("avg #\(Int(p.rounded()))").font(.caption.monospacedDigit()).foregroundStyle(DS.textSecondary)
                        }
                    }
                    .frame(minHeight: DS.minTouch)
                }
            }
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.dsMetric).foregroundStyle(DS.text).lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.caption).foregroundStyle(DS.textSecondary).lineLimit(1)
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.cardRaised, in: RoundedRectangle(cornerRadius: DS.smallRadius, style: .continuous))
    }

    private func load() async {
        do {
            let result = try await model.seoClient.app(appId)
            seo = result; error = nil; failed = false
            let ids = result.competitors.map(\.appId)
            if !ids.isEmpty, let apps = try? await model.client.lookup(ids: ids, country: "us") {
                names = Dictionary(apps.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            }
        } catch let e as AppSEOError {
            error = e; failed = true
        } catch where !error.isCancellation {
            self.error = nil; failed = true
        } catch {}
    }
}

/// How many keywords rank #1, #2–3, #4–10 and #11–100, as one bar.
private struct PositionBands: View {
    let metrics: AppSEO.Metrics

    var body: some View {
        let bands: [(String, Int, Color)] = [
            ("#1", metrics.pos1, DS.positive),
            ("#2–3", metrics.pos2to3, DS.series[0]),
            ("#4–10", metrics.pos4to10, DS.series[1]),
            ("#11–100", metrics.pos11to100, DS.textTertiary.opacity(0.5)),
        ]
        let total = max(1, bands.reduce(0) { $0 + $1.1 })
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(bands, id: \.0) { b in
                        if b.1 > 0 { b.2.frame(width: max(3, geo.size.width * CGFloat(b.1) / CGFloat(total))) }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
            .frame(height: 10)
            HStack(spacing: 12) {
                ForEach(bands, id: \.0) { b in
                    HStack(spacing: 4) {
                        Circle().fill(b.2).frame(width: 8, height: 8)
                        Text("\(b.0) \(b.1.formatted())").font(.caption).foregroundStyle(DS.textSecondary)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
