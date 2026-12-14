import SwiftUI
import ASOKit

struct SettingsView: View {
    /// True inside the Mac Settings window (no Done button or navigation chrome).
    var embedded = false
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var showCode = false
    @State private var codeInput = ""
    @State private var working = false
    @State private var message: String?
    @State private var confirmWipe = false
    @State private var confirmRestore = false
    @State private var infoTopic: InfoTopic?

    var body: some View {
        if embedded {
            form
        } else {
            NavigationStack {
                form
                    .navigationTitle("Settings")
                    .inlineTitle()
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            }
            .sheetFrame(width: 560, height: 680)
        }
    }

    private var form: some View {
        @Bindable var model = model
        return Form {
            Section {
                NavigationLink {
                    CountryList(country: $model.defaultCountry)
                } label: {
                    let s = Storefront.forCode(model.defaultCountry)
                    LabeledContent("Default country", value: "\(s.flag) \(s.name)")
                }
                .accessibilityIdentifier("defaultCountry")
            } header: { Text("Store") } footer: { Text("Used for new apps, research and charts. Chart history is recorded in all \(Storefront.all.count) App Store countries.") }

            Section {
                LabeledContent("SerpApi", value: model.keywordStatus.map { $0.serpapi ? "Connected" : "No key" } ?? "Checking…")
                LabeledContent("SearchApi", value: model.keywordStatus.map { $0.searchapi ? "Connected" : "No key" } ?? "Checking…")
                if let s = model.keywordStatus {
                    LabeledContent("Checks today", value: "\(s.usedToday) of \(s.dailyLimit)")
                }
            } header: { Text("Keyword data") } footer: {
                Text("Search ranks for any app and Google Trends come from SerpApi or SearchApi. Their keys are stored on the server as Supabase secrets (SERPAPI_API_KEY, SEARCHAPI_API_KEY), never in the app.")
            }
            .task { await model.loadKeywordStatus() }

            Section {
                Toggle("Back up automatically", isOn: $model.autoBackup)
                LabeledContent("Last backup", value: model.lastBackup?.relative ?? "Never")
                Button { Task { working = true; await model.backupNow(); message = model.syncStatus; working = false } } label: {
                    Label("Back up now", systemImage: "icloud.and.arrow.up")
                }
                .disabled(working)
                Button { confirmRestore = true } label: { Label("Restore from backup", systemImage: "icloud.and.arrow.down") }
                    .disabled(working)
                if working { ProgressView() }
                if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
            } header: { Text("Cloud backup") } footer: {
                Text("Apps, keywords, rank history and drafts are backed up to ASO's server, tied to this install's private recovery code.")
            }

            Section {
                HStack {
                    Text(showCode ? model.identity.recoveryCode : String(repeating: "•", count: 24))
                        .font(.system(.footnote, design: .monospaced)).textSelection(.enabled).lineLimit(2)
                    Spacer()
                    Button(showCode ? "Hide" : "Show") { showCode.toggle() }.buttonStyle(.borderless)
                }
                .frame(minHeight: DS.minTouch)
                Button { Platform.copy(model.identity.recoveryCode); message = "Recovery code copied." } label: { Label("Copy recovery code", systemImage: "doc.on.doc") }
                TextField("Paste a recovery code (ASO1-…)", text: $codeInput).plainTextEntry()
                Button("Restore with code") {
                    Task {
                        working = true
                        defer { working = false }
                        do {
                            let found = try await model.restoreFromCloud(using: codeInput)
                            message = found ? "Restored your workspace." : "No backup found for that code."
                            if found { codeInput = "" }
                        } catch { message = error.localizedDescription }
                    }
                }
                .disabled(codeInput.isEmpty || working)
            } header: { Text("Recovery code") } footer: {
                Text("Use it to restore everything on a new install, or to move between your iPhone and Mac. Keep it private.")
            }

            Section("Data") {
                if let data = try? model.makeBackup().encoded(), let json = String(data: data, encoding: .utf8) {
                    ShareLink(item: json, preview: SharePreview("ASO export")) { Label("Export as JSON", systemImage: "square.and.arrow.up") }
                }
                Button(role: .destructive) { confirmWipe = true } label: { Label("Delete all local data", systemImage: "trash") }
            }

            Section {
                Button("How it works") { infoTopic = .how }
                Button("Data sources") { infoTopic = .data }
                Button("Privacy") { infoTopic = .privacy }
            } header: { Text("About") } footer: {
                Text("Keyword scoring is ported from AsoBeast, the open-source ASO tool (AGPL-3.0). Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0").")
            }
        }
        .formStyle(.grouped)
        .sheet(item: $infoTopic) { InfoSheet(topic: $0) }
        .confirmationDialog("Delete all apps, keywords and history on this \(Platform.deviceName)?", isPresented: $confirmWipe, titleVisibility: .visible) {
            Button("Delete everything", role: .destructive) { model.deleteAll(); message = "Local data deleted." }
        }
        .confirmationDialog("Replace local data with your cloud backup?", isPresented: $confirmRestore, titleVisibility: .visible) {
            Button("Restore from cloud", role: .destructive) {
                Task {
                    working = true
                    defer { working = false }
                    do { message = try await model.restoreFromCloud() ? "Restored your workspace." : "No cloud backup yet." }
                    catch { message = error.localizedDescription }
                }
            }
        }
    }
}

enum InfoTopic: String, Identifiable {
    case how, data, privacy
    var id: String { rawValue }
    var title: String {
        switch self {
        case .how: return "How it works"
        case .data: return "Data sources"
        case .privacy: return "Privacy"
        }
    }
    var body: String {
        switch self {
        case .how:
            return """
            Rank tracking: each check runs a real App Store search for your keyword and records where your app (and each competitor) appears in the top 200.

            Visibility: a 0–100 score that weights each keyword's position by its search volume, so ranking #1 for a popular term counts far more than #40 for a niche one.

            Volume is estimated from how early Apple's autocomplete suggests the term. Difficulty combines the ratings strength of the top 10 apps with how many of them target the term in their title. Opportunity rewards high volume with low difficulty.
            """
        case .data:
            return """
            ASO uses Apple's public endpoints: the iTunes Search and Lookup APIs, App Store autocomplete, the top-charts RSS feeds and the customer-reviews RSS feed, in the storefront you choose.

            Apple rate-limits these endpoints, so large refreshes are paced. Estimates are directional, not Apple's internal numbers.
            """
        case .privacy:
            return """
            Everything lives on your device. If cloud backup is on, a copy of your workspace is stored on ASO's server, keyed by a random install ID and secret. There's no account, no tracking and no ads.
            """
        }
    }
}

struct InfoSheet: View {
    let topic: InfoTopic
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                Text(topic.body).font(.body).foregroundStyle(DS.text).padding(DS.gutter).frame(maxWidth: .infinity, alignment: .leading)
            }
            .canvasBackground()
            .navigationTitle(topic.title)
            .inlineTitle()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .sheetFrame(width: 480, height: 420)
    }
}
