import SwiftUI
import ASOKit

struct SettingsView: View {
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
        @Bindable var model = model
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    SheetHeader(eyebrow: "ASO", title: "Settings") { dismiss() }

                    section("Default country") {
                        CountryMenu(country: $model.defaultCountry)
                        Text("Used for new apps, research and charts.").font(.system(size: 12)).foregroundStyle(Theme.textTertiary)
                    }

                    section("Cloud backup") {
                        Toggle(isOn: $model.autoBackup) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Back up automatically").font(.asoBodyMedium).foregroundStyle(.white)
                                Text(model.lastBackup.map { "Last backup \($0.formatted(.relative(presentation: .named)))" } ?? "Not backed up yet")
                                    .font(.system(size: 12)).foregroundStyle(Theme.textTertiary)
                            }
                        }
                        .tint(Theme.positive)
                        .frame(minHeight: 48)
                        HStack(spacing: 10) {
                            Button {
                                Task { working = true; await model.backupNow(); message = model.syncStatus; working = false }
                            } label: { Label("Back up now", systemImage: "icloud.and.arrow.up") }
                                .buttonStyle(.pill(.primary, size: .medium))
                            Button { confirmRestore = true } label: { Label("Restore", systemImage: "icloud.and.arrow.down") }
                                .buttonStyle(.pill(.secondary, size: .medium))
                        }
                        .disabled(working)
                        if working { ProgressView().tint(.white) }
                        if let message { Text(message).font(.asoCaption).foregroundStyle(Theme.textSecondary) }
                    }

                    section("Recovery code") {
                        Text("Use this code to restore your apps, keywords and history on a new install. Keep it private.")
                            .font(.asoCaption).foregroundStyle(Theme.textSecondary)
                        Text(showCode ? model.identity.recoveryCode : String(repeating: "•", count: 28))
                            .font(.system(size: 13, design: .monospaced)).foregroundStyle(.white)
                            .textSelection(.enabled)
                            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        HStack(spacing: 10) {
                            Button(showCode ? "Hide" : "Show") { showCode.toggle() }
                                .buttonStyle(.pill(.secondary, size: .small))
                            Button("Copy") { UIPasteboard.general.string = model.identity.recoveryCode; message = "Recovery code copied" }
                                .buttonStyle(.pill(.secondary, size: .small))
                        }
                        Divider().overlay(Theme.hairline)
                        Eyebrow("Restore from another device")
                        GlassField(placeholder: "Paste recovery code (ASO1-…)", text: $codeInput, systemImage: "key")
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
                        .buttonStyle(.pill(.primary, size: .medium))
                        .disabled(codeInput.isEmpty || working)
                    }

                    section("Data") {
                        if let data = try? model.makeBackup().encoded(), let json = String(data: data, encoding: .utf8) {
                            ShareLink(item: json, preview: SharePreview("ASO export")) {
                                Label("Export as JSON", systemImage: "square.and.arrow.up")
                                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, minHeight: 50)
                                    .background(Theme.surfaceRaised, in: Capsule())
                                    .overlay(Capsule().strokeBorder(Theme.hairline))
                            }
                        }
                        Button(role: .destructive) { confirmWipe = true } label: { Label("Delete all local data", systemImage: "trash") }
                            .buttonStyle(.pill(.danger, size: .medium))
                    }

                    section("About") {
                        aboutRow("How it works") { infoTopic = .how }
                        aboutRow("Data sources") { infoTopic = .data }
                        aboutRow("Privacy") { infoTopic = .privacy }
                        Text("Keyword scoring is ported from AsoBeast, the open-source ASO tool (AGPL-3.0). Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0").")
                            .font(.system(size: 12)).foregroundStyle(Theme.textTertiary)
                    }
                }
                .padding(Theme.pagePadding)
            }
            .scrollDismissesKeyboard(.interactively)
            .asoBackground(aurora: false)
            .toolbar(.hidden, for: .navigationBar)
        }
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
        .sheet(item: $infoTopic) { InfoSheet(topic: $0) }
        .confirmationDialog("Delete all apps, keywords and history on this iPhone?", isPresented: $confirmWipe, titleVisibility: .visible) {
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

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Eyebrow(title)
            content()
        }
        .glassPanel()
    }

    private func aboutRow(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).font(.asoBodyMedium).foregroundStyle(.white)
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.textTertiary)
            }
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
