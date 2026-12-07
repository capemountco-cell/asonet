import SwiftUI
import ASOKit

/// First run: hero (mirrors the reference landing), country, then the user's app.
struct OnboardingView: View {
    enum Step { case hero, country, app }
    @Environment(AppModel.self) private var model
    @State private var step: Step = .hero
    @State private var infoSheet: InfoTopic?

    var body: some View {
        ZStack {
            switch step {
            case .hero: hero.transition(.opacity)
            case .country: countryStep.transition(.move(edge: .trailing).combined(with: .opacity))
            case .app: appStep.transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.9), value: step)
        .sheet(item: $infoSheet) { InfoSheet(topic: $0) }
    }

    // MARK: Hero

    private var hero: some View {
        ZStack(alignment: .bottom) {
            HeroBackdrop()
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    ASOLogo(height: 32)
                    Spacer()
                    Text(Storefront.forCode(model.defaultCountry).flag)
                        .font(.system(size: 18))
                        .frame(width: 44, height: 44)
                        .background(Theme.surfaceRaised, in: Circle())
                        .overlay(Circle().strokeBorder(Theme.hairline))
                        .accessibilityLabel("Country \(Storefront.forCode(model.defaultCountry).name)")
                }
                .padding(.top, 8)
                Spacer()
                Eyebrow("App Store Optimization · Free", color: .white.opacity(0.55))
                    .padding(.bottom, 14)
                (Text("Rank higher on\nthe App Store.\n") + Text("Every keyword.").foregroundColor(.white.opacity(0.6)))
                    .font(.asoHero)
                    .tracking(-1)
                    .foregroundStyle(.white)
                    .lineSpacing(-2)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Track daily rankings, research keywords and fix your metadata — no accounts, no bs.")
                    .font(.system(size: 16))
                    .foregroundStyle(.white.opacity(0.75))
                    .lineSpacing(3)
                    .padding(.top, 16)
                    .padding(.bottom, 28)
                Button("Get Started") { step = .country }
                    .buttonStyle(.pill)
                HStack(spacing: 4) {
                    footerLink("How it works", .how)
                    Text("·").foregroundStyle(Theme.textTertiary)
                    footerLink("Data sources", .data)
                    Text("·").foregroundStyle(Theme.textTertiary)
                    footerLink("Privacy", .privacy)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 6)
            }
            .padding(.horizontal, Theme.pagePadding)
            .padding(.bottom, 8)
        }
        .background(Color.black.ignoresSafeArea())
    }

    private func footerLink(_ title: String, _ topic: InfoTopic) -> some View {
        Button(title) { infoSheet = topic }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.white.opacity(0.6))
            .frame(minHeight: 44)
            .padding(.horizontal, 6)
    }

    // MARK: Country

    private var countryStep: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    backButton { step = .hero }
                    PageHeader(eyebrow: "Step 1 of 2", title: "Where do you sell?", subtitle: "Rankings and keyword volume differ by country. You can change this anytime.")
                    FlowLayout(spacing: 8) {
                        ForEach(Storefront.all) { store in
                            Chip(title: "\(store.flag)  \(store.name)", isSelected: model.defaultCountry == store.code) {
                                model.defaultCountry = store.code
                            }
                        }
                    }
                    .glassPanel()
                }
                .padding(.horizontal, Theme.pagePadding)
                .padding(.bottom, 24)
            }
            BottomBar {
                Button("Continue") { step = .app }.buttonStyle(.pill)
            }
        }
        .asoBackground()
    }

    // MARK: App

    private var appStep: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    backButton { step = .country }
                    PageHeader(eyebrow: "Step 2 of 2", title: "Add your app", subtitle: "Search by name or paste your App Store link. We'll suggest starter keywords from your listing.")
                    AppSearchView(country: model.defaultCountry, actionTitle: "Track") { app in
                        let tracked = model.addApp(app, country: model.defaultCountry)
                        model.hasOnboarded = true
                        Task { await model.refresh(tracked) }
                    }
                }
                .padding(.horizontal, Theme.pagePadding)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            BottomBar {
                Button("Skip — explore first") { model.hasOnboarded = true }
                    .buttonStyle(.pill(.secondary))
            }
        }
        .asoBackground()
    }

    private func backButton(_ action: @escaping () -> Void) -> some View {
        CircleIconButton(systemName: "chevron.left", label: "Back", action: action)
            .padding(.top, 8)
    }
}

/// Full-bleed hero art: aurora plus a soft "ranking chart" motif, darkened like the reference photo.
private struct HeroBackdrop: View {
    @State private var animate = false
    var body: some View {
        GeometryReader { geo in
            ZStack {
                AuroraBackdrop()
                // Rising rank bars motif.
                HStack(alignment: .bottom, spacing: 14) {
                    ForEach(0..<7, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(LinearGradient(colors: [Theme.accent.opacity(0.55), Theme.accent2.opacity(0.15)], startPoint: .top, endPoint: .bottom))
                            .frame(height: geo.size.height * (animate ? CGFloat(0.12 + Double(i) * 0.06) : 0.05))
                    }
                }
                .padding(.horizontal, 30)
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.top, geo.size.height * 0.1)
                .opacity(0.5)
                .blur(radius: 1)
                LinearGradient(colors: [.black.opacity(0.1), .black.opacity(0.55), .black.opacity(0.95)], startPoint: .top, endPoint: .bottom)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .onAppear { withAnimation(.spring(response: 1.4, dampingFraction: 0.8).delay(0.2)) { animate = true } }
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
    var paragraphs: [String] {
        switch self {
        case .how: return [
            "Add your app and the keywords you care about. Each refresh searches the App Store for every keyword and records where your app — and your competitors — rank in the top 200.",
            "Volume, difficulty and opportunity scores (0–100) come from AsoBeast's open-source formulas: how early Apple's autocomplete suggests a term, how strong the top-10 apps are (ratings) and how many of them target the term in their title.",
            "Optimize drafts your title, subtitle and 100-character keyword field, shows which tracked keywords the draft covers and flags wasted characters.",
        ]
        case .data: return [
            "All App Store data comes from Apple's public endpoints: the iTunes Search & Lookup APIs, App Store search autocomplete, RSS top charts and RSS customer reviews.",
            "Apple limits how fast these can be called (about 20 searches a minute), so refreshing many keywords takes a little while. Scores are estimates, not Apple's internal popularity numbers.",
        ]
        case .privacy: return [
            "There are no accounts. Your apps, keywords and rank history live on this iPhone.",
            "Cloud backup (on by default, switch it off in Settings) stores that data under a random device id protected by a secret only this device and your recovery code know. Nothing else is collected; there is no tracking or analytics.",
        ]
        }
    }
}

struct InfoSheet: View {
    let topic: InfoTopic
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Eyebrow("ASO")
                    Spacer()
                    CircleIconButton(systemName: "xmark", label: "Close") { dismiss() }
                }
                Text(topic.title).font(.asoTitle).foregroundStyle(.white)
                ForEach(topic.paragraphs, id: \.self) { p in
                    Text(p).font(.system(size: 16)).foregroundStyle(Theme.textSecondary).lineSpacing(4)
                }
            }
            .padding(24)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color(white: 0.04))
        .presentationCornerRadius(28)
    }
}
