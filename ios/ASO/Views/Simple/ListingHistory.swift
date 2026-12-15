import SwiftUI
import ASOKit

// MARK: - Screenshots you can enlarge

/// A horizontal row of screenshots; tapping one opens it full screen.
struct ScreenshotRow: View {
    let urls: [String]
    var height: CGFloat = 280
    var label = "Screenshot"
    let onOpen: (Int) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(urls.enumerated()), id: \.offset) { i, s in
                    Button { onOpen(i) } label: {
                        AsyncImage(url: storeImageURL(s, width: Int(height * 1.4))) { $0.resizable().scaledToFit() } placeholder: {
                            DS.cardRaised.aspectRatio(0.46, contentMode: .fit)
                        }
                        .frame(height: height)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(DS.border))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(label) \(i + 1) of \(urls.count)")
                    .accessibilityHint("Opens it full screen")
                }
            }
        }
    }
}

/// What the viewer shows: a set of images and which one to start on.
struct ScreenshotSet: Identifiable {
    let id = UUID()
    let urls: [String]
    let start: Int
    var label: String?
}

/// Full-screen screenshot viewer: swipe or use the arrows to move, pinch or double-tap to zoom.
struct ScreenshotViewer: View {
    @Environment(\.dismiss) private var dismiss
    let set: ScreenshotSet
    @State private var index = 0
    @State private var zoom: CGFloat = 1
    @State private var lastZoom: CGFloat = 1
    @State private var offset: CGSize = .zero

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            AsyncImage(url: storeImageURL(set.urls[index], width: 1200)) { $0.resizable().scaledToFit() } placeholder: {
                ProgressView().tint(.white)
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .scaleEffect(zoom)
            .offset(offset)
            .padding(.horizontal, 12)
            .padding(.vertical, 64)
            .id(index)
            .gesture(
                MagnifyGesture()
                    .onChanged { zoom = min(max(lastZoom * $0.magnification, 1), 4) }
                    .onEnded { _ in lastZoom = zoom; if zoom == 1 { offset = .zero } }
            )
            .simultaneousGesture(
                DragGesture(minimumDistance: 20)
                    .onChanged { v in if zoom > 1 { offset = v.translation } }
                    .onEnded { v in
                        guard zoom == 1 else { return }
                        if v.translation.width < -60 { go(1) } else if v.translation.width > 60 { go(-1) }
                        else if v.translation.height > 120 { dismiss() }
                    }
            )
            .onTapGesture(count: 2) {
                withAnimation(.spring(duration: 0.25)) {
                    if zoom > 1 { zoom = 1; offset = .zero } else { zoom = 2 }
                    lastZoom = zoom
                }
            }
            .accessibilityLabel("Screenshot \(index + 1) of \(set.urls.count)")
            .accessibilityAdjustableAction { d in
                switch d { case .increment: go(1); case .decrement: go(-1); default: break }
            }

            VStack {
                HStack {
                    Text("\(index + 1) of \(set.urls.count)\(set.label.map { " · \($0)" } ?? "")")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.headline)
                            .frame(width: DS.minTouch, height: DS.minTouch)
                            .background(.white.opacity(0.14), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                    .keyboardShortcut(.cancelAction)
                }
                Spacer()
                HStack {
                    arrow("chevron.left", "Previous screenshot", -1, disabled: index == 0)
                        .keyboardShortcut(.leftArrow, modifiers: [])
                    Spacer()
                    Text(DS.isMac ? "Arrow keys or pinch to zoom" : "Swipe · pinch to zoom")
                        .font(.caption).foregroundStyle(.white.opacity(0.6))
                    Spacer()
                    arrow("chevron.right", "Next screenshot", 1, disabled: index >= set.urls.count - 1)
                        .keyboardShortcut(.rightArrow, modifiers: [])
                }
            }
            .foregroundStyle(.white)
            .padding(16)
        }
        .onAppear { index = min(max(set.start, 0), set.urls.count - 1) }
        .preferredColorScheme(.dark)
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 760)
        #endif
    }

    private func arrow(_ icon: String, _ label: String, _ d: Int, disabled: Bool) -> some View {
        Button { go(d) } label: {
            Image(systemName: icon).font(.title3.weight(.semibold))
                .frame(width: DS.minTouch, height: DS.minTouch)
                .background(.white.opacity(0.14), in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.3 : 1)
        .accessibilityLabel(label)
    }

    private func go(_ d: Int) {
        let next = min(max(index + d, 0), set.urls.count - 1)
        guard next != index else { return }
        withAnimation(.easeOut(duration: 0.2)) { index = next; zoom = 1; lastZoom = 1; offset = .zero }
    }
}

extension View {
    /// Full screen on iPhone and iPad, a large sheet on the Mac.
    func screenshotViewer(_ item: Binding<ScreenshotSet?>) -> some View {
        #if os(iOS)
        fullScreenCover(item: item) { ScreenshotViewer(set: $0) }
        #else
        sheet(item: item) { ScreenshotViewer(set: $0) }
        #endif
    }
}

// MARK: - Listing history

/// How the App Store listing changed over time: icon, name, screenshots, description and version.
struct ListingHistoryCard: View {
    @Environment(AppModel.self) private var model
    let appId: Int
    let country: String
    let openImages: (ScreenshotSet) -> Void

    @State private var history: MetaHistory?
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Label("History", systemImage: "clock.arrow.circlepath").font(.headline).foregroundStyle(DS.text)
                Spacer()
                if let h = history, let since = h.since {
                    Text("\(h.changeCount > 0 ? "\(h.changeCount) change\(h.changeCount == 1 ? "" : "s") · " : "")since \(since.formatted(date: .abbreviated, time: .omitted))")
                        .font(.caption).foregroundStyle(DS.textTertiary)
                }
            }
            if let history {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(history.entries) { e in
                        HistoryEntryRow(entry: e, last: e.id == history.entries.last?.id, openImages: openImages)
                    }
                }
                if history.changeCount == 0 {
                    Text("The listing is checked every day. When the icon, name, screenshots, description or version change, the old and new versions show up here.")
                        .font(.caption).foregroundStyle(DS.textSecondary)
                        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                        .background(DS.cardRaised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            } else if failed {
                ErrorNote(message: "Couldn't load the listing history.") { Task { await load() } }
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 60)
            }
        }
        .card()
        .task(id: "\(appId)-\(country)") { await load() }
    }

    private func load() async {
        do { history = try await model.metaClient.history(appId: appId, country: country); failed = false }
        catch where !error.isCancellation { failed = true }
        catch {}
    }
}

private struct HistoryEntryRow: View {
    let entry: MetaHistory.Entry
    let last: Bool
    let openImages: (ScreenshotSet) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Circle().fill(entry.first ? DS.textTertiary : DS.accent).frame(width: 9, height: 9).padding(.top, 4)
                if !last { Rectangle().fill(DS.border).frame(width: 1.5).frame(maxHeight: .infinity) }
            }
            .frame(width: 10)
            VStack(alignment: .leading, spacing: 10) {
                Text(entry.at.formatted(date: .abbreviated, time: .omitted)).font(.caption.weight(.semibold)).foregroundStyle(DS.textTertiary)
                if entry.first {
                    Text("Started tracking this listing\(entry.snapshot.version.map { " at version \($0)" } ?? "").")
                        .font(.subheadline).foregroundStyle(DS.text)
                } else {
                    ForEach(entry.changes) { c in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(c.field.title).font(.subheadline.weight(.semibold)).foregroundStyle(DS.text)
                            ChangeDetail(change: c, openImages: openImages)
                        }
                    }
                }
            }
            .padding(.bottom, last ? 0 : 18)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .contain)
    }
}

private struct ChangeDetail: View {
    let change: MetaHistory.Change
    let openImages: (ScreenshotSet) -> Void
    @State private var more = false

    var body: some View {
        switch change.field {
        case .icon:
            HStack(spacing: 10) {
                AppIcon(url: storeImageURL(change.before.text, width: 128), size: 48).opacity(0.85)
                Image(systemName: "arrow.right").foregroundStyle(DS.textTertiary)
                AppIcon(url: storeImageURL(change.after.text, width: 128), size: 48)
            }
            .accessibilityElement().accessibilityLabel("Old icon, then new icon")
        case .screenshots, .ipadScreenshots:
            VStack(alignment: .leading, spacing: 8) {
                shots("Before", change.before.images)
                shots("After", change.after.images)
            }
        case .description:
            descriptionDiff
        case .version:
            VStack(alignment: .leading, spacing: 4) {
                swap(change.before.text, change.after.text)
                if let notes = versionNotes, !notes.isEmpty {
                    Text(notes).font(.footnote).foregroundStyle(DS.textSecondary).lineLimit(3)
                }
            }
        default:
            swap(change.before.text, change.after.text)
        }
    }

    private func shots(_ label: String, _ urls: [String]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(label) · \(urls.count)").font(.caption.weight(.medium)).foregroundStyle(DS.textTertiary)
            ScreenshotRow(urls: urls, height: 120, label: "\(label) screenshot") {
                openImages(ScreenshotSet(urls: urls, start: $0, label: label))
            }
        }
    }

    private func swap(_ before: String, _ after: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { old(before); Image(systemName: "arrow.right").font(.caption).foregroundStyle(DS.textTertiary); new(after) }
            VStack(alignment: .leading, spacing: 2) { old(before); new(after) }
        }
        .accessibilityElement().accessibilityLabel("Was \(before.isEmpty ? "empty" : before), now \(after.isEmpty ? "empty" : after)")
    }

    private func old(_ s: String) -> some View {
        Text(s.isEmpty ? "–" : s).font(.subheadline).strikethrough(color: DS.negative).foregroundStyle(DS.textTertiary)
    }

    private func new(_ s: String) -> some View {
        Text(s.isEmpty ? "–" : s).font(.subheadline.weight(.semibold)).foregroundStyle(DS.positive)
    }

    private var versionNotes: String? {
        if case .version(_, let notes) = change.after { notes } else { nil }
    }

    @ViewBuilder private var descriptionDiff: some View {
        let d = TextDiff.lines(change.before.text, change.after.text)
        let pairs = min(d.removed.count, d.added.count)
        let rows: [(String, String)] = Array(zip(d.removed.prefix(pairs), d.added.prefix(pairs)))
            + d.removed.dropFirst(pairs).map { ($0, "") } + d.added.dropFirst(pairs).map { ("", $0) }
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(rows.prefix(more ? rows.count : 3).enumerated()), id: \.offset) { _, r in
                paragraph(r.0, r.1)
            }
            if rows.count > 3 {
                Button(more ? "Show less" : "Show all \(rows.count) changed paragraphs") { withAnimation { more.toggle() } }
                    .font(.footnote.weight(.semibold)).frame(minHeight: DS.minTouch)
            }
        }
    }

    private func paragraph(_ before: String, _ after: String) -> some View {
        var text = AttributedString()
        if before.isEmpty || after.isEmpty {
            var a = AttributedString(before.isEmpty ? after : before)
            if after.isEmpty { a.strikethroughStyle = Text.LineStyle.single; a.foregroundColor = DS.textTertiary }
            text = a
        } else {
            for seg in TextDiff.words(before, after) {
                var a = AttributedString(seg.text)
                switch seg.kind {
                case .same: break
                case .removed:
                    a.strikethroughStyle = Text.LineStyle.single
                    a.foregroundColor = DS.textTertiary
                    a.backgroundColor = DS.negativeSoft
                case .added:
                    a.backgroundColor = DS.positiveSoft
                    a.foregroundColor = DS.positiveInk
                }
                text += a
            }
        }
        let tint = before.isEmpty ? DS.positiveSoft.opacity(0.5) : after.isEmpty ? DS.negativeSoft.opacity(0.5) : DS.cardRaised
        return Text(text).font(.subheadline).foregroundStyle(DS.text)
            .padding(.horizontal, 8).padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tint, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}
