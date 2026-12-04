import SwiftUI

/// The shared pill look behind `PrimaryButton`, `SecondaryButton` and the filled `DestructiveButton`.
struct PPPillButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, destructive }

    @Environment(\.isEnabled) private var enabled
    let kind: Kind
    var isLoading = false

    func makeBody(configuration: Configuration) -> some View {
        let active = enabled || isLoading
        configuration.label
            .ppText(.bodyStrong, color: foreground(active: active))
            .multilineTextAlignment(.center)
            .opacity(isLoading ? 0 : 1)
            .overlay { if isLoading { ProgressView().tint(foreground(active: true)) } }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: PP.Size.button)
            .background(background(active: active), in: Capsule())
            .overlay { if kind == .secondary { Capsule().strokeBorder(PP.Color.line, lineWidth: 1) } }
            .opacity(configuration.isPressed ? 0.82 : 1)
            .contentShape(Capsule())
    }

    private func foreground(active: Bool) -> Color {
        guard active else { return PP.Color.muted }
        return kind == .secondary ? PP.Color.ink : .white
    }

    private func background(active: Bool) -> Color {
        switch kind {
        case .primary: active ? PP.Color.forest : PP.Color.paperDeep
        case .secondary: PP.Color.card
        case .destructive: active ? PP.Color.clay : PP.Color.paperDeep
        }
    }
}

/// The one Forest pill of a screen (54pt). `isLoading` shows a spinner and blocks taps; `.disabled` greys it.
struct PrimaryButton: View {
    private let title: String
    private let isLoading: Bool
    private let action: () -> Void

    init(_ title: String, isLoading: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.isLoading = isLoading
        self.action = action
    }

    var body: some View {
        Button(action: action) { Text(title) }
            .buttonStyle(PPPillButtonStyle(kind: .primary, isLoading: isLoading))
            .disabled(isLoading)
    }
}

/// The white pill with a Line border and Ink text (54pt), for the second choice beside a primary action.
struct SecondaryButton: View {
    private let title: String
    private let isLoading: Bool
    private let action: () -> Void

    init(_ title: String, isLoading: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.isLoading = isLoading
        self.action = action
    }

    var body: some View {
        Button(action: action) { Text(title) }
            .buttonStyle(PPPillButtonStyle(kind: .secondary, isLoading: isLoading))
            .disabled(isLoading)
    }
}

/// A Forest text link with no background (17/500), at least 44pt tall.
struct TextButton: View {
    @Environment(\.isEnabled) private var enabled
    private let title: String
    private let style: PP.TextStyle
    private let action: () -> Void

    /// - Parameter style: `.bodyMedium` by default; pass `.secondaryMedium` for the small 15pt links.
    init(_ title: String, style: PP.TextStyle = .bodyMedium, action: @escaping () -> Void) {
        self.title = title
        self.style = style
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .ppText(style, color: enabled ? PP.Color.forest : PP.Color.muted)
                .frame(minWidth: PP.Size.touch, minHeight: PP.Size.touch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A destructive action: Clay text by default, or the Clay pill (`filled: true`) for the final confirm only.
struct DestructiveButton: View {
    @Environment(\.isEnabled) private var enabled
    private let title: String
    private let filled: Bool
    private let isLoading: Bool
    private let action: () -> Void

    init(_ title: String, filled: Bool = false, isLoading: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.filled = filled
        self.isLoading = isLoading
        self.action = action
    }

    var body: some View {
        if filled {
            Button(role: .destructive, action: action) { Text(title) }
                .buttonStyle(PPPillButtonStyle(kind: .destructive, isLoading: isLoading))
                .disabled(isLoading)
        } else {
            Button(role: .destructive, action: action) {
                Text(title)
                    .ppText(.bodyMedium, color: enabled ? PP.Color.clay : PP.Color.muted)
                    .opacity(isLoading ? 0 : 1)
                    .overlay { if isLoading { ProgressView().tint(PP.Color.clay) } }
                    .frame(maxWidth: .infinity, minHeight: PP.Size.touch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isLoading)
        }
    }
}

#Preview {
    VStack(spacing: 12) {
        PrimaryButton("Save expense") {}
        PrimaryButton("Saving", isLoading: true) {}
        PrimaryButton("Save expense") {}.disabled(true)
        SecondaryButton("Scan a receipt") {}
        TextButton("See all") {}
        DestructiveButton("Delete entry") {}
        DestructiveButton("Delete my account", filled: true) {}
    }
    .padding(16)
    .background(PP.Color.paper)
}
