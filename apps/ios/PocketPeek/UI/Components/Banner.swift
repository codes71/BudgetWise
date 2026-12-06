import SwiftUI

/// A message strip above the tab bar or at the foot of a sheet: notice, error, offline or undo.
struct Banner: View {
    enum Kind { case notice, error, offline, undo, success }

    @Environment(\.locale) private var locale
    private let kind: Kind
    private let message: String
    private let actionTitle: String?
    private let action: (() -> Void)?
    private let onDismiss: (() -> Void)?

    /// - Parameters:
    ///   - actionTitle: an inline action such as "Undo" or "Sign in".
    ///   - onDismiss: shows a close button when set.
    init(_ kind: Kind, message: String, actionTitle: String? = nil, action: (() -> Void)? = nil,
         onDismiss: (() -> Void)? = nil) {
        self.kind = kind
        self.message = message
        self.actionTitle = actionTitle
        self.action = action
        self.onDismiss = onDismiss
    }

    private var symbol: String {
        switch kind {
        case .notice: "info.circle"
        case .error: "exclamationmark.triangle"
        case .offline: "wifi.slash"
        case .undo: "trash"
        case .success: "checkmark.circle"
        }
    }

    private var background: Color {
        switch kind {
        case .notice: PP.Color.card
        case .error: PP.Color.claySoft
        case .offline: PP.Color.paperDeep
        case .undo: PP.Color.forest
        case .success: PP.Color.mint
        }
    }

    private var foreground: Color {
        if kind == .undo { return .white }
        return kind == .success ? PP.Color.forest : PP.Color.ink
    }
    private var accent: Color {
        switch kind {
        case .error: PP.Color.clay
        case .undo: .white
        default: PP.Color.forest
        }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(accent)
                .accessibilityHidden(true)
            Text(message)
                .ppText(.secondary, color: foreground, burmese: message.hasMyanmarScript ? true : nil)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle).ppText(.secondaryStrong, color: accent)
                        .frame(minWidth: PP.Size.touch, minHeight: PP.Size.touch)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(foreground)
                        .frame(width: PP.Size.touch, height: PP.Size.touch)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(locale.isBurmese ? "ပိတ်မည်" : "Dismiss")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, onDismiss == nil && action == nil ? 14 : 4)
        .frame(maxWidth: .infinity, minHeight: 48)
        .background(background, in: RoundedRectangle(cornerRadius: PP.Radius.cardSmall, style: .continuous))
        .overlay {
            if kind == .notice {
                RoundedRectangle(cornerRadius: PP.Radius.cardSmall, style: .continuous).strokeBorder(PP.Color.line, lineWidth: 1)
            }
        }
        .accessibilityElement(children: .contain)
        // A banner must not bury the screen it sits on: it stops growing at the first accessibility size.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

#Preview {
    VStack(spacing: 8) {
        Banner(.notice, message: "Entries are saved on this iPhone. Sync will retry when available.", onDismiss: {})
        Banner(.error, message: "This entry changed or was deleted. Refresh and try again.", onDismiss: {})
        Banner(.offline, message: "Offline. Entries stay on this iPhone.")
        Banner(.undo, message: "Entry deleted", actionTitle: "Undo", action: {})
        Banner(.notice, message: "Session expired. Sign in to sync.", actionTitle: "Sign in", action: {})
    }
    .padding(16)
    .background(PP.Color.paper)
}
