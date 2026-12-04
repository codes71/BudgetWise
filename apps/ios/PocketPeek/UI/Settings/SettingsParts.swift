import SwiftUI
import PocketPeekCore

/// A Settings section: a mono header over one card of rows, with an optional muted footer.
struct SettingsSection<Content: View>: View {
    private let title: String
    private let footer: String?
    private let content: Content

    init(_ title: String, footer: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.footer = footer
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: PP.Space.s) {
            MonoLabel(title).padding(.horizontal, PP.Space.xs)
                .accessibilityAddTraits(.isHeader)
            PPCard { content }
            if let footer {
                Text(footer).ppText(.secondary, burmese: footer.hasMyanmarScript ? true : nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, PP.Space.xs)
            }
        }
        .padding(.top, PP.Space.s)
    }
}

/// One 52pt Settings row: a title, an optional second line, and an optional value, icon or chevron at the end.
/// With an action the whole row is a button.
struct SettingsRow<Trailing: View>: View {
    @Environment(\.isEnabled) private var enabled
    private let title: String
    private let detail: String?
    private let tint: Color
    private let detailTint: Color
    private let medium: Bool
    private let showsDivider: Bool
    private let action: (() -> Void)?
    private let trailing: Trailing

    init(_ title: String, detail: String? = nil, tint: Color = PP.Color.ink, detailTint: Color = PP.Color.muted,
         medium: Bool = false, showsDivider: Bool = true, action: (() -> Void)? = nil,
         @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.detail = detail
        self.tint = tint
        self.detailTint = detailTint
        self.medium = medium
        self.showsDivider = showsDivider
        self.action = action
        self.trailing = trailing()
    }

    var body: some View {
        if let action {
            Button(action: action) { row }
                .buttonStyle(.plain)
        } else {
            row.accessibilityElement(children: .combine)
        }
    }

    private var row: some View {
        VStack(spacing: 0) {
            HStack(spacing: PP.Space.m) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).ppText(medium ? .bodyMedium : .body, color: tint, burmese: title.hasMyanmarScript ? true : nil)
                        .fixedSize(horizontal: false, vertical: true)
                    if let detail {
                        Text(detail).ppText(.secondary, color: detailTint, burmese: detail.hasMyanmarScript ? true : nil)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                trailing
            }
            .padding(.vertical, PP.Space.s)
            .frame(maxWidth: .infinity, minHeight: PP.Size.labeledRow, alignment: .leading)
            .opacity(enabled ? 1 : 0.45)
            if showsDivider { PPDivider() }
        }
        .contentShape(Rectangle())
    }
}

extension SettingsRow where Trailing == EmptyView {
    init(_ title: String, detail: String? = nil, tint: Color = PP.Color.ink, detailTint: Color = PP.Color.muted,
         medium: Bool = false, showsDivider: Bool = true, action: (() -> Void)? = nil) {
        self.init(title, detail: detail, tint: tint, detailTint: detailTint, medium: medium, showsDivider: showsDivider,
                  action: action) { EmptyView() }
    }
}

/// A Settings row with a switch.
struct SettingsToggleRow: View {
    let title: String
    @Binding var isOn: Bool
    var showsDivider = true

    var body: some View {
        VStack(spacing: 0) {
            Toggle(isOn: $isOn) {
                Text(title).ppText(.body, burmese: title.hasMyanmarScript ? true : nil)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .toggleStyle(.pp)
            .padding(.vertical, PP.Space.s)
            .frame(maxWidth: .infinity, minHeight: PP.Size.labeledRow)
            if showsDivider { PPDivider() }
        }
    }
}

/// The chevron at the end of a row that opens something.
struct SettingsChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(PP.Color.muted)
            .accessibilityHidden(true)
    }
}

/// The account at the top of Settings and Delete account: initials in a Mint circle, the name, the email.
struct SettingsIdentityCard: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let name: String?
    let email: String

    private var initials: String {
        let source = (name?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? email
        let words = source.split(whereSeparator: { $0 == " " || $0 == "." || $0 == "@" }).prefix(2)
        let letters = words.compactMap { $0.first }.map(String.init).joined().uppercased()
        return letters.isEmpty ? "?" : letters
    }

    var body: some View {
        let shownName = (name?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
        PPCard(verticalPadding: PP.Space.l) {
            HStack(spacing: 14) {
                if !typeSize.isAccessibilitySize {
                    Text(initials).ppText(.bodyStrong, color: PP.Color.forest, burmese: initials.hasMyanmarScript ? true : nil)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(width: 48, height: 48)
                        .background(PP.Color.mint, in: Circle())
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 0) {
                    if let shownName {
                        Text(shownName).ppText(.bodyStrong, burmese: shownName.hasMyanmarScript ? true : nil)
                            .lineLimit(2)
                    }
                    // A long email breaks onto more lines instead of being cut: it is how the account is told apart.
                    Text(email).ppText(shownName == nil ? .bodyStrong : .secondary, color: shownName == nil ? PP.Color.ink : PP.Color.muted)
                        .lineLimit(3)
                        .truncationMode(.middle)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// An inline message on the Settings screens: Clay soft for a problem, Mint soft for a calm note, with an
/// optional action under the text.
struct SettingsNotice: View {
    enum Kind { case error, info }
    let kind: Kind
    let message: String
    var systemImage: String?
    var actionTitle: String?
    var action: (() -> Void)?

    private var tint: Color { kind == .error ? PP.Color.clay : PP.Color.forest }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if let systemImage {
                    Image(systemName: systemImage).font(.system(size: 16, weight: .medium)).foregroundStyle(tint)
                        .accessibilityHidden(true)
                }
                Text(message).ppText(.secondaryStrong, color: tint, burmese: message.hasMyanmarScript ? true : nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle).ppText(.secondaryStrong, color: tint, burmese: actionTitle.hasMyanmarScript ? true : nil)
                        .underline()
                        .frame(minHeight: PP.Size.touch, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, PP.Space.l)
        .padding(.vertical, actionTitle == nil ? PP.Space.m : PP.Space.s)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .background(kind == .error ? PP.Color.claySoft : PP.Color.mintSoft,
                    in: RoundedRectangle(cornerRadius: PP.Radius.cardSmall, style: .continuous))
    }
}

#if DEBUG
/// The `-ui-screen` name, so the Settings screens can open in the state the gallery asked for.
enum SettingsDebug {
    static let state: String = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-ui-screen"), index + 1 < arguments.count else { return "" }
        return arguments[index + 1]
    }()
}
#endif
