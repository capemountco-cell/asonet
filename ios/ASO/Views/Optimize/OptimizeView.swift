import SwiftUI
import SwiftData
import ASOKit

struct OptimizeView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \TrackedApp.addedAt) private var apps: [TrackedApp]

    private var selected: TrackedApp? {
        if let id = model.optimizeAppID, let app = apps.first(where: { $0.persistentModelID == id }) { return app }
        return apps.first
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    PageHeader(eyebrow: "Metadata workbench", title: "Optimize", subtitle: "Draft your title, subtitle and keyword field, and see what each change covers before you ship.")
                    if apps.isEmpty {
                        EmptyStatePanel(systemImage: "wand.and.stars", title: "Add an app first",
                                        message: "Optimization works from your tracked keywords.", actionTitle: "Go to Apps") { model.selectedTab = .apps }
                    } else {
                        if apps.count > 1 {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(apps) { app in
                                        Chip(title: app.name, isSelected: app.persistentModelID == selected?.persistentModelID) {
                                            model.optimizeAppID = app.persistentModelID
                                        }
                                    }
                                }
                            }
                        }
                        if let app = selected {
                            MetadataEditor(app: app).id(app.persistentModelID)
                        }
                    }
                }
                .padding(.horizontal, Theme.pagePadding)
                .padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.interactively)
            .asoBackground()
            .toolbar(.hidden, for: .navigationBar)
        }
    }
}

struct MetadataEditor: View {
    @Environment(AppModel.self) private var model
    @Bindable var app: TrackedApp
    @State private var copied = false
    @State private var confirmReset = false

    private var indexedWords: Set<String> {
        Coverage.indexedWords(title: app.draftTitle, subtitle: app.draftSubtitle, keywordField: app.draftKeywords)
    }

    private var keywordsByValue: [TrackedKeyword] {
        app.keywords.sorted { ($0.opportunity ?? $0.volume ?? 0) > ($1.opportunity ?? $1.volume ?? 0) }
    }

    var body: some View {
        let indexed = indexedWords
        let covered = app.keywords.filter { Coverage.isCovered($0.term, indexed: indexed) }
        let issues = MetadataLint.lint(title: app.draftTitle, subtitle: app.draftSubtitle, keywordField: app.draftKeywords, brand: app.name.components(separatedBy: CharacterSet(charactersIn: ":-–—|")).first)
        let missing = missingWords(indexed: indexed)

        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 18) {
                MetadataField(label: "Title", text: $app.draftTitle, limit: MetadataLimits.title, prompt: "App name + top keyword")
                MetadataField(label: "Subtitle", text: $app.draftSubtitle, limit: MetadataLimits.subtitle, prompt: "Your value in a few keywords")
                MetadataField(label: "Keyword field", text: $app.draftKeywords, limit: MetadataLimits.keywordField, prompt: "comma,separated,words,no,spaces", multiline: true)
            }
            .glassPanel()
            .onChange(of: app.draftTitle) { _, _ in touch() }
            .onChange(of: app.draftSubtitle) { _, _ in touch() }
            .onChange(of: app.draftKeywords) { _, _ in touch() }

            HStack(spacing: 10) {
                Button {
                    let priority = keywordsByValue.filter { !Coverage.isCovered($0.term, indexed: indexed) }.map(\.term)
                    app.draftKeywords = KeywordField.optimize(field: app.draftKeywords, title: app.draftTitle, subtitle: app.draftSubtitle, priority: priority)
                } label: { Label("Auto-fill keywords", systemImage: "sparkles") }
                    .buttonStyle(.pill(.primary, size: .medium))
                Button {
                    UIPasteboard.general.string = "Title: \(app.draftTitle)\nSubtitle: \(app.draftSubtitle)\nKeywords: \(app.draftKeywords)"
                    withAnimation { copied = true }
                    Task { try? await Task.sleep(nanoseconds: 1_500_000_000); withAnimation { copied = false } }
                } label: { Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") }
                    .buttonStyle(.pill(.secondary, size: .medium, fullWidth: false))
            }

            // Coverage
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        Eyebrow("Keyword coverage")
                        Text("\(covered.count) of \(app.keywords.count)").font(.asoNumber).foregroundStyle(.white)
                    }
                    Spacer()
                    Text(app.keywords.isEmpty ? "" : "\(Int(Double(covered.count) / Double(max(app.keywords.count, 1)) * 100))%")
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.scoreColor(Int(Double(covered.count) / Double(max(app.keywords.count, 1)) * 100)))
                }
                if app.keywords.isEmpty {
                    Text("Track keywords for this app to see which ones your draft covers.").font(.asoCaption).foregroundStyle(Theme.textSecondary)
                } else {
                    FlowLayout(spacing: 6) {
                        ForEach(keywordsByValue) { k in
                            let ok = Coverage.isCovered(k.term, indexed: indexed)
                            HStack(spacing: 4) {
                                Image(systemName: ok ? "checkmark" : "circle.dashed").font(.system(size: 10, weight: .bold))
                                Text(k.term).font(.system(size: 13, weight: .medium))
                            }
                            .foregroundStyle(ok ? Theme.positive : Theme.textSecondary)
                            .padding(.horizontal, 10).padding(.vertical, 7)
                            .background((ok ? Theme.positive : Color.white).opacity(ok ? 0.12 : 0.05), in: Capsule())
                        }
                    }
                    Text("Apple combines words from your title, subtitle and keyword field, so a keyword counts as covered when all its words appear somewhere.")
                        .font(.system(size: 12)).foregroundStyle(Theme.textTertiary)
                }
            }
            .glassPanel()

            if !missing.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Eyebrow("Missing words · tap to add")
                    FlowLayout(spacing: 8) {
                        ForEach(missing, id: \.self) { word in
                            Chip(title: word, systemImage: "plus", isSelected: false) { append(word) }
                        }
                    }
                }
                .glassPanel()
            }

            // Lint
            VStack(alignment: .leading, spacing: 12) {
                Eyebrow(issues.isEmpty ? "Checks · all clear" : "Checks · \(issues.count) to review")
                if issues.isEmpty {
                    Label("No problems found. Nice work.", systemImage: "checkmark.seal.fill").font(.asoBody).foregroundStyle(Theme.positive)
                }
                ForEach(issues) { issue in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: icon(issue.severity)).foregroundStyle(color(issue.severity)).frame(width: 20)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(issue.field.uppercased()).font(.system(size: 10, weight: .bold)).kerning(1.2).foregroundStyle(Theme.textTertiary)
                            Text(issue.message).font(.asoCaption).foregroundStyle(.white.opacity(0.9))
                        }
                    }
                    .frame(minHeight: 36, alignment: .topLeading)
                }
            }
            .glassPanel()

            Button("Reset draft to live listing") { confirmReset = true }
                .buttonStyle(.pill(.ghost, size: .medium))
                .confirmationDialog("Reset your draft?", isPresented: $confirmReset, titleVisibility: .visible) {
                    Button("Reset", role: .destructive) {
                        app.draftTitle = String(app.name.prefix(MetadataLimits.title))
                        app.draftSubtitle = ""
                        app.draftKeywords = ""
                    }
                }
            Text("Drafts save automatically on this iPhone. Paste them into App Store Connect when you're ready to ship.")
                .font(.system(size: 12)).foregroundStyle(Theme.textTertiary)
        }
    }

    private func missingWords(indexed: Set<String>) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for k in keywordsByValue {
            for w in Coverage.missingWords(k.term, indexed: indexed) where seen.insert(TextNormalizer.singular(w)).inserted {
                out.append(w)
            }
        }
        return Array(out.prefix(24))
    }

    private func append(_ word: String) {
        let current = KeywordField.parse(app.draftKeywords).phrases
        guard KeywordField.chars(current + [word]) <= MetadataLimits.keywordField else {
            model.lastError = "The keyword field is full. Remove a word to add “\(word)”."
            return
        }
        app.draftKeywords = (current + [word]).joined(separator: ",")
    }

    private func touch() {
        app.draftUpdatedAt = Date()
        model.save()
        model.scheduleBackup()
    }

    private func icon(_ s: MetadataLint.Severity) -> String {
        switch s { case .error: return "xmark.octagon.fill"; case .warn: return "exclamationmark.triangle.fill"; case .info: return "info.circle.fill" }
    }
    private func color(_ s: MetadataLint.Severity) -> Color {
        switch s { case .error: return Theme.negative; case .warn: return Theme.warning; case .info: return Theme.accent }
    }
}

/// Labeled field with live character counter and limit bar.
struct MetadataField: View {
    let label: String
    @Binding var text: String
    let limit: Int
    let prompt: String
    var multiline = false

    var body: some View {
        let count = text.count
        let over = count > limit
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Eyebrow(label)
                Spacer()
                Text("\(count)/\(limit)")
                    .font(.system(size: 13, weight: .semibold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(over ? Theme.negative : count >= Int(Double(limit) * 0.7) ? Theme.positive : Theme.textSecondary)
            }
            Group {
                if multiline {
                    TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Theme.textTertiary), axis: .vertical)
                        .lineLimit(2...5)
                } else {
                    TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Theme.textTertiary))
                }
            }
            .font(.system(size: 17))
            .foregroundStyle(.white)
            .textInputAutocapitalization(multiline ? .never : .words)
            .autocorrectionDisabled(multiline)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(minHeight: 52)
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(over ? Theme.negative.opacity(0.7) : Theme.hairline))
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.06))
                    Capsule().fill(over ? Theme.negative : Color.white.opacity(0.7))
                        .frame(width: geo.size.width * min(CGFloat(count) / CGFloat(limit), 1))
                }
            }
            .frame(height: 3)
        }
    }
}
