import SwiftUI
import SwiftData
import ASOKit

/// Metadata workbench: draft title, subtitle and keyword field with live coverage and checks.
struct MetadataEditor: View {
    @Environment(AppModel.self) private var model
    @Bindable var app: TrackedApp
    @State private var copied = false
    @State private var confirmReset = false

    private var keywordsByValue: [TrackedKeyword] {
        app.keywords.sorted { ($0.opportunity ?? $0.volume ?? 0) > ($1.opportunity ?? $1.volume ?? 0) }
    }

    var body: some View {
        let indexed = Coverage.indexedWords(title: app.draftTitle, subtitle: app.draftSubtitle, keywordField: app.draftKeywords)
        let covered = app.keywords.filter { Coverage.isCovered($0.term, indexed: indexed) }
        let brand = app.name.components(separatedBy: CharacterSet(charactersIn: ":-–—|")).first
        let issues = MetadataLint.lint(title: app.draftTitle, subtitle: app.draftSubtitle, keywordField: app.draftKeywords, brand: brand)
        let missing = missingWords(indexed: indexed)
        let percent = app.keywords.isEmpty ? 0 : Int(Double(covered.count) / Double(app.keywords.count) * 100)

        LazyVGrid(columns: [GridItem(.adaptive(minimum: 380), spacing: 16, alignment: .top)], spacing: 16) {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 16) {
                    SectionTitle("Draft listing", subtitle: "Saved automatically on this \(Platform.deviceName)")
                    MetadataField(label: "Title", text: $app.draftTitle, limit: MetadataLimits.title, prompt: "App name + top keyword")
                    MetadataField(label: "Subtitle", text: $app.draftSubtitle, limit: MetadataLimits.subtitle, prompt: "Your value in a few keywords")
                    MetadataField(label: "Keyword field", text: $app.draftKeywords, limit: MetadataLimits.keywordField, prompt: "comma,separated,words,no,spaces", multiline: true)
                    HStack(spacing: 10) {
                        Button {
                            let priority = keywordsByValue.filter { !Coverage.isCovered($0.term, indexed: indexed) }.map(\.term)
                            app.draftKeywords = KeywordField.optimize(field: app.draftKeywords, title: app.draftTitle, subtitle: app.draftSubtitle, priority: priority)
                        } label: { Label("Auto-fill", systemImage: "sparkles") }
                            .buttonStyle(.primary)
                            .accessibilityIdentifier("autofill")
                        Button {
                            Platform.copy("Title: \(app.draftTitle)\nSubtitle: \(app.draftSubtitle)\nKeywords: \(app.draftKeywords)")
                            withAnimation { copied = true }
                            Task { try? await Task.sleep(nanoseconds: 1_500_000_000); withAnimation { copied = false } }
                        } label: { Label(copied ? "Copied" : "Copy all", systemImage: copied ? "checkmark" : "doc.on.doc") }
                            .buttonStyle(.secondaryTinted)
                    }
                    Button("Reset to live listing", role: .destructive) { confirmReset = true }
                        .font(.subheadline).frame(minHeight: DS.minTouch)
                }
                .card()
                .onChange(of: app.draftTitle) { _, _ in touch() }
                .onChange(of: app.draftSubtitle) { _, _ in touch() }
                .onChange(of: app.draftKeywords) { _, _ in touch() }

                checksCard(issues)
            }

            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle("Keyword coverage", subtitle: "\(covered.count) of \(app.keywords.count) tracked keywords") {
                        Text(app.keywords.isEmpty ? "—" : "\(percent)%").font(.title2.weight(.bold)).monospacedDigit()
                            .foregroundStyle(app.keywords.isEmpty ? DS.textTertiary : DS.scoreColor(percent))
                    }
                    if app.keywords.isEmpty {
                        Text("Track keywords for this app to see which ones your draft covers.").font(.subheadline).foregroundStyle(DS.textSecondary)
                    } else {
                        ProgressView(value: Double(percent), total: 100).tint(DS.scoreColor(percent))
                        FlowLayout(spacing: 6) {
                            ForEach(keywordsByValue) { k in
                                let ok = Coverage.isCovered(k.term, indexed: indexed)
                                HStack(spacing: 4) {
                                    Image(systemName: ok ? "checkmark" : "circle.dashed").font(.system(size: 10, weight: .bold))
                                    Text(k.term).font(.footnote.weight(.medium))
                                }
                                .foregroundStyle(ok ? DS.positive : DS.textSecondary)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background((ok ? DS.positive : DS.textTertiary).opacity(0.12), in: Capsule())
                            }
                        }
                        Text("Apple combines words across title, subtitle and keyword field, so a keyword counts as covered when all its words appear somewhere.")
                            .font(.caption).foregroundStyle(DS.textTertiary)
                    }
                }
                .card()

                if !missing.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle("Missing words", subtitle: "Tap to add to the keyword field")
                        FlowLayout(spacing: 8) {
                            ForEach(missing, id: \.self) { word in
                                Chip(title: word, systemImage: "plus") { append(word) }
                            }
                        }
                    }
                    .card()
                }

                preview
            }
        }
        .confirmationDialog("Reset your draft?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset", role: .destructive) {
                app.draftTitle = String(app.name.prefix(MetadataLimits.title))
                app.draftSubtitle = ""
                app.draftKeywords = ""
            }
        }
    }

    /// How the draft looks in search results.
    private var preview: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Search result preview")
            HStack(spacing: 12) {
                AppIcon(url: app.iconURL, size: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.draftTitle.isEmpty ? app.name : app.draftTitle).font(.body.weight(.semibold)).foregroundStyle(DS.text).lineLimit(1)
                    Text(app.draftSubtitle.isEmpty ? "Subtitle" : app.draftSubtitle).font(.footnote).foregroundStyle(app.draftSubtitle.isEmpty ? DS.textTertiary : DS.textSecondary).lineLimit(1)
                    if let r = app.rating { HStack(spacing: 4) { StarRating(rating: r, size: 9); Text(app.ratingCount?.compact ?? "").font(.caption2).foregroundStyle(DS.textTertiary) } }
                }
                Spacer()
                Text("Get").font(.subheadline.weight(.bold)).foregroundStyle(DS.accent)
                    .padding(.horizontal, 16).padding(.vertical, 6)
                    .background(DS.accent.opacity(0.12), in: Capsule())
            }
            .padding(12)
            .background(DS.cardRaised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .card()
    }

    private func checksCard(_ issues: [MetadataLint.Issue]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Checks", subtitle: issues.isEmpty ? "All clear" : "\(issues.count) to review")
            if issues.isEmpty {
                Label("No problems found. Nice work.", systemImage: "checkmark.seal.fill").font(.subheadline).foregroundStyle(DS.positive)
            }
            ForEach(issues) { issue in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: icon(issue.severity)).foregroundStyle(color(issue.severity)).frame(width: 20)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(issue.field.capitalized).font(.caption.weight(.semibold)).foregroundStyle(DS.textTertiary)
                        Text(issue.message).font(.subheadline).foregroundStyle(DS.text)
                    }
                }
                .frame(minHeight: 36, alignment: .topLeading)
            }
        }
        .card()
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
        switch s { case .error: return DS.negative; case .warn: return DS.warning; case .info: return DS.accent }
    }
}

/// Labelled field with a live character counter and limit bar.
struct MetadataField: View {
    let label: String
    @Binding var text: String
    let limit: Int
    let prompt: String
    var multiline = false

    var body: some View {
        let count = text.count
        let over = count > limit
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label).font(.subheadline.weight(.semibold)).foregroundStyle(DS.text)
                Spacer()
                Text("\(count)/\(limit)").font(.footnote.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(over ? DS.negative : count >= Int(Double(limit) * 0.7) ? DS.positive : DS.textTertiary)
            }
            Group {
                if multiline {
                    TextField(prompt, text: $text, axis: .vertical).lineLimit(2...5).plainTextEntry()
                } else {
                    TextField(prompt, text: $text).wordsCapitalized()
                }
            }
            .textFieldStyle(.plain)
            .font(.body)
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .frame(minHeight: 48)
            .background(DS.cardRaised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(over ? DS.negative : DS.border))
            .accessibilityIdentifier("field-\(label)")
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(DS.border)
                    Capsule().fill(over ? DS.negative : DS.accent)
                        .frame(width: geo.size.width * min(CGFloat(count) / CGFloat(limit), 1))
                }
            }
            .frame(height: 3)
        }
    }
}
