import SwiftUI

extension View {
    /// A floating surface: Liquid Glass on macOS 26 and later, a bordered material before that.
    @ViewBuilder
    func glassPanel(cornerRadius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(macOS 26, *) {
            // A light fill above the glass keeps page text from showing through the controls.
            background(Color(nsColor: .windowBackgroundColor).opacity(0.45), in: shape)
                .glassEffect(.regular, in: shape)
        } else {
            background(.thickMaterial, in: shape)
                .overlay { shape.strokeBorder(.separator) }
                .shadow(color: .black.opacity(0.2), radius: 16, y: 6)
        }
    }

    /// The capsule system toolbars put around their controls.
    @ViewBuilder
    func controlCapsule() -> some View {
        if #available(macOS 26, *) {
            glassEffect(.regular.interactive(), in: .capsule)
        } else {
            background(.quaternary, in: .capsule)
        }
    }
}

/// Icon-only button for toolbars and panels.
struct ToolButton: View {
    let name: LocalizedStringKey
    let symbol: String
    var enabled = true
    let action: () -> Void
    @State private var isHovered = false

    init(_ name: LocalizedStringKey, _ symbol: String, enabled: Bool = true, action: @escaping () -> Void) {
        self.name = name
        self.symbol = symbol
        self.enabled = enabled
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .fontWeight(.medium)
                .frame(width: 30, height: 28)
                .background(.primary.opacity(isHovered && enabled ? 0.08 : 0), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .foregroundStyle(enabled ? .primary : .tertiary)
        .disabled(!enabled)
        .onHover { isHovered = $0 }
        .help(name)
        .accessibilityLabel(name)
    }
}

struct SecurityIcon: View {
    let security: BrowserTab.Security

    var body: some View {
        switch security {
        case .none:
            EmptyView()
        case .secure:
            Image(systemName: "lock.fill").imageScale(.small).foregroundStyle(.secondary)
                .accessibilityLabel("Secure")
        case .mixed:
            Image(systemName: "lock.trianglebadge.exclamationmark").foregroundStyle(.secondary)
                .accessibilityLabel("Some content is not secure")
        case .insecure:
            Label("Not Secure", systemImage: "lock.open.fill").foregroundStyle(.red)
        }
    }
}
