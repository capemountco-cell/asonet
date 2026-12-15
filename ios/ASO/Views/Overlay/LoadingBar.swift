import SwiftUI

/// A thin bar under the navigation bar that slides in while anything is loading
/// (charts, keyword checks, App Store lookups) and slides out when it's done.
struct LoadingBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let busy = model.activeLoads > 0
        ZStack(alignment: .top) {
            if busy {
                IndeterminateBar()
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .animation(.easeInOut(duration: 0.25), value: busy)
        .allowsHitTesting(false)
        .accessibilityElement()
        .accessibilityLabel(busy ? "Loading" : "")
        .accessibilityHidden(!busy)
    }
}

/// A segment that sweeps across a faint track, over and over.
struct IndeterminateBar: View {
    var height: CGFloat = 3
    @State private var sweep = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            Capsule()
                .fill(LinearGradient(colors: [DS.accent.opacity(0.4), DS.accent, DS.accent.opacity(0.4)],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(width: w * 0.38, height: height)
                .offset(x: sweep ? w : -w * 0.38)
        }
        .frame(height: height)
        .background(DS.accent.opacity(0.14))
        .clipped()
        .onAppear {
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: false)) { sweep = true }
        }
    }
}

extension View {
    /// Shows the app-wide loading bar along the top edge of this screen.
    func loadingBar() -> some View {
        overlay(alignment: .top) { LoadingBar() }
    }
}
