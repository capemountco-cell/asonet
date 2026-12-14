import SwiftUI
import ASOKit

struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @State private var step = 0

    var body: some View {
        ZStack {
            DS.canvas.ignoresSafeArea()
            if step == 0 {
                welcome.transition(.asymmetric(insertion: .opacity, removal: .move(edge: .leading).combined(with: .opacity)))
            } else {
                addApp.transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: step)
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    HStack(spacing: 10) {
                        BrandMark(size: 40)
                        Text("ASO").font(.title2.weight(.bold)).foregroundStyle(DS.text)
                    }
                    .padding(.top, 24)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Grow your App Store downloads").font(.largeTitle.weight(.bold)).foregroundStyle(DS.text)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Track keyword ranks, research what people search, and tune your listing, all from real App Store data.")
                            .font(.title3).foregroundStyle(DS.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    VStack(spacing: 12) {
                        feature("list.number", DS.accent, "Daily rank tracking", "Positions for every keyword, with history and movers.")
                        feature("magnifyingglass", DS.series[1], "Keyword research", "Volume, difficulty and opportunity for any term.")
                        feature("person.2", DS.series[2], "Competitor intelligence", "See where rivals rank and the keywords they win.")
                        feature("text.cursor", DS.positive, "Metadata workbench", "Draft title, subtitle and keywords with live checks.")
                    }
                }
                .padding(.horizontal, 24)
                .frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            VStack(spacing: 8) {
                Button("Get started") { step = 1 }
                    .buttonStyle(.primary)
                    .accessibilityIdentifier("getStarted")
                Text("No account needed").font(.footnote).foregroundStyle(DS.textTertiary)
            }
            .padding(24)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
    }

    private func feature(_ icon: String, _ color: Color, _ title: String, _ text: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.body.weight(.semibold)).foregroundStyle(color)
                .frame(width: 40, height: 40)
                .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold)).foregroundStyle(DS.text)
                Text(text).font(.subheadline).foregroundStyle(DS.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .card(padding: 14)
    }

    private var addApp: some View {
        @Bindable var model = model
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Button { step = 0 } label: { Label("Back", systemImage: "chevron.left").font(.body.weight(.medium)) }
                    .buttonStyle(.plain).foregroundStyle(DS.accent).frame(minHeight: DS.minTouch)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Step 2 of 2").font(.footnote.weight(.semibold)).foregroundStyle(DS.accent)
                    Text("Which app should we track?").font(.title.weight(.bold)).foregroundStyle(DS.text)
                    Text("Search by name or paste an App Store link. We'll suggest starter keywords from its listing.")
                        .font(.body).foregroundStyle(DS.textSecondary)
                }
                HStack(spacing: 8) {
                    Text("Store").font(.subheadline.weight(.medium)).foregroundStyle(DS.textSecondary)
                    CountryPicker(country: $model.defaultCountry)
                    Spacer()
                }
                AppSearchPanel(country: model.defaultCountry) { picked in
                    let tracked = model.addApp(picked, country: model.defaultCountry)
                    model.hasOnboarded = true
                    model.openApp(tracked)
                    Task { await model.refresh(tracked, force: true) }
                }
                Button("Skip and explore first") { model.hasOnboarded = true }
                    .buttonStyle(.secondaryTinted)
                    .accessibilityIdentifier("skipOnboarding")
            }
            .padding(24)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
    }
}
