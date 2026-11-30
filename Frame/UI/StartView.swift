import SwiftUI

/// What an empty tab shows.
struct StartView: View {
    @Environment(BrowserModel.self) private var browser
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        ZStack {
            StartBackground()
            VStack(spacing: 40) {
                HStack(spacing: 12) {
                    FrameLogo()
                    Text("Frame").font(.system(size: 30, weight: .semibold)).tracking(-0.6)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Frame")
                searchField
            }
            .frame(maxWidth: 640)
            .padding(.horizontal, 40)
            .padding(.bottom, 60)
        }
        .foregroundStyle(Color.frameText)
    }

    /// Typing here continues in the toolbar, where the suggestion is.
    private var searchField: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .medium)).foregroundStyle(Color.frameSecondary)
            TextField("Search or enter address", text: $text, prompt: Text("Search or enter address").foregroundStyle(Color.frameSecondary))
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .focused($isFocused)
            HStack(spacing: 4) {
                KeyCap("⌘")
                KeyCap("L")
            }
            .accessibilityHidden(true)
        }
        .font(.system(size: 16))
        .padding(.leading, 20)
        .padding(.trailing, 12)
        .frame(height: 54)
        .floating(.framePill, radius: 27)
        .shadow(color: .black.opacity(0.3), radius: 15, y: 10)
        .contentShape(.capsule(style: .circular))
        .simultaneousGesture(TapGesture().onEnded { browser.editAddress() })
        .onChange(of: text) { _, typed in
            guard !typed.isEmpty else { return }
            browser.editAddress(typed: typed)
            text = ""
        }
        .onAppear(perform: focus)
        .onChange(of: browser.selectedTab.id) { focus() }
        .onChange(of: browser.isEditingAddress) { focus() }
    }

    /// Ready for typing whenever the toolbar isn't.
    private func focus() {
        guard !browser.isEditingAddress else { return }
        Task { isFocused = !browser.isEditingAddress }
    }
}

private struct FrameLogo: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 9, style: .circular)
            .stroke(Color.frameText, lineWidth: 2.5)
            .frame(width: 32, height: 32)
            .overlay(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 5, style: .circular)
                    .fill(Color.accentColor)
                    .frame(width: 16, height: 16)
                    .offset(x: 10, y: 10)
            }
            .frame(width: 38, height: 38)
    }
}

private struct KeyCap: View {
    let key: String
    init(_ key: String) { self.key = key }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .circular)
        Text(key)
            .font(.system(size: 12))
            .foregroundStyle(Color.frameControl)
            .frame(width: 22, height: 22)
            .background(Color.overlay(0.08, light: 0.05), in: shape)
            .overlay { shape.strokeBorder(Color.overlay(0.1, light: 0.08)) }
    }
}

/// Frames within frames, over a glow in the accent colour.
private struct StartBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let isDark = scheme == .dark
        Canvas { context, size in
            func glow(x: Double, y: Double, width: Double, height: Double, opacity: Double) {
                var context = context
                context.translateBy(x: size.width * x, y: size.height * y)
                context.scaleBy(x: size.width * width, y: size.height * height)
                context.fill(
                    Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)),
                    with: .radialGradient(
                        Gradient(colors: [.accentColor.opacity(opacity), .accentColor.opacity(0)]),
                        center: .zero, startRadius: 0, endRadius: 0.7))
            }
            glow(x: 0.5, y: 0.38, width: 0.6, height: 0.55, opacity: isDark ? 0.28 : 0.16)
            glow(x: 0.78, y: 0.85, width: 0.4, height: 0.4, opacity: isDark ? 0.12 : 0.07)

            // Each frame is 1.19 times the one inside it, and a little clearer. The design has nine;
            // larger windows get more, until they would be out of sight.
            var frame = CGSize(width: 384, height: 246)
            var radius = 17.0, opacity = 0.042
            while frame.width < size.width * 1.2 || frame.height < size.height * 1.2 {
                let rect = CGRect(
                    x: (size.width - frame.width) / 2, y: (size.height - frame.height) / 2,
                    width: frame.width, height: frame.height)
                context.stroke(
                    RoundedRectangle(cornerRadius: radius, style: .circular).path(in: rect),
                    with: .color((isDark ? Color.white : .black).opacity(opacity)))
                frame = CGSize(width: frame.width * 1.1915, height: frame.height * 1.1915)
                radius *= 1.18
                opacity = min(opacity + 0.011, 0.13)
            }
        }
        .background(Color.framePage)
        .accessibilityHidden(true)
    }
}
