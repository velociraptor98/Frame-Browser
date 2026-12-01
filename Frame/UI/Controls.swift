import SwiftUI

/// Icon-only button for toolbars and panels.
struct ToolButton: View {
    let name: LocalizedStringKey
    let symbol: String
    var enabled = true
    var width: CGFloat = 34
    var height: CGFloat = 30
    var radius: CGFloat = 15
    let action: () -> Void
    @State private var isHovered = false

    init(
        _ name: LocalizedStringKey, _ symbol: String, enabled: Bool = true,
        width: CGFloat = 34, height: CGFloat = 30, radius: CGFloat = 15, action: @escaping () -> Void
    ) {
        self.name = name
        self.symbol = symbol
        self.enabled = enabled
        self.width = width
        self.height = height
        self.radius = radius
        self.action = action
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .circular)
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .frame(width: width, height: height)
                .background(Color.overlay(isHovered && enabled ? 0.08 : 0), in: shape)
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .foregroundStyle(enabled ? Color.frameControl : Color.frameDisabled)
        .disabled(!enabled)
        .onHover { isHovered = $0 }
        .help(name)
        .accessibilityLabel(name)
    }
}

/// A key of a shortcut.
struct KeyCap: View {
    let key: String
    private let isSmall: Bool
    private let height: CGFloat

    init(_ key: String, isSmall: Bool = false, height: CGFloat? = nil) {
        self.key = key
        self.isSmall = isSmall
        self.height = height ?? (isSmall ? 18 : 22)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: isSmall ? 5 : 6, style: .circular)
        Text(key)
            .font(.system(size: isSmall ? 11 : 12))
            .foregroundStyle(isSmall ? Color.frameSecondary : .frameControl)
            .padding(.horizontal, isSmall ? 4 : 6)
            .frame(minWidth: isSmall ? 18 : 22)
            .frame(height: height)
            .background(Color.overlay(isSmall ? 0.06 : 0.08, light: 0.05), in: shape)
            .overlay { if !isSmall { shape.strokeBorder(Color.overlay(0.1, light: 0.08)) } }
    }
}

struct SecurityIcon: View {
    let security: BrowserTab.Security

    var body: some View {
        switch security {
        case .none:
            EmptyView()
        case .secure:
            Image(systemName: "lock").imageScale(.small).foregroundStyle(Color.frameSecondary)
                .accessibilityLabel("Secure")
        case .mixed:
            Image(systemName: "lock.trianglebadge.exclamationmark").foregroundStyle(Color.frameSecondary)
                .accessibilityLabel("Some content is not secure")
        case .insecure:
            Label("Not Secure", systemImage: "lock.open.fill").foregroundStyle(.red)
        }
    }
}
