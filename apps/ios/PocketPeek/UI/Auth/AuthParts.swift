import SwiftUI
import UIKit
import PocketPeekCore

/// Pieces shared by the Auth and Onboarding screens only.
enum AuthLinks {
    static let privacy = URL(string: "https://budgetwis3.vercel.app/privacy")
}

/// The app mark from the Welcome artboard: a Mint coin rising out of a Forest pocket.
struct AuthBrandMark: View {
    var size: CGFloat = 56

    var body: some View {
        let unit = size / 56
        ZStack(alignment: .topLeading) {
            PP.Color.forest
            Circle().fill(PP.Color.mint)
                .frame(width: 28 * unit, height: 28 * unit)
                .offset(x: 14 * unit, y: 22 * unit)
            PP.Color.forest
                .frame(width: size, height: 22 * unit)
                .offset(y: 34 * unit)
            Capsule().fill(PP.Color.sage)
                .frame(width: 36 * unit, height: 2 * unit)
                .offset(x: 10 * unit, y: 33 * unit)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 16 * unit, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// The white language pill: a globe and the current language, opening the two choices.
struct AuthLanguageMenu: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        let burmese = store.language == "my"
        Menu {
            Picker(store.text("Language", "ဘာသာစကား"), selection: $store.language) {
                Text("English").tag("en")
                Text("မြန်မာ").tag("my")
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "globe").font(.system(size: 16, weight: .medium)).foregroundStyle(PP.Color.forest)
                Text(burmese ? "မြန်မာ" : "English")
                    .ppText(.secondaryMedium, color: PP.Color.ink, burmese: burmese)
                    .lineLimit(1)
            }
            .padding(.leading, 12)
            .padding(.trailing, 14)
            .frame(minHeight: PP.Size.touch)
            .background(PP.Color.card, in: Capsule())
            .overlay { Capsule().strokeBorder(PP.Color.line, lineWidth: 1) }
            .contentShape(Capsule())
        }
        .accessibilityLabel(store.text("Language", "ဘာသာစကား"))
        .accessibilityValue(burmese ? "မြန်မာ" : "English")
        // The pill keeps its shape at very large text sizes, like the nav bar it sits in.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// "Your entries stay private to your account. Privacy policy", the whole line opening the policy.
struct AuthPrivacyLink: View {
    @EnvironmentObject private var store: AppStore
    /// Welcome shows the reassurance sentence in front of the link; the forms show the link alone.
    var showsSentence = true

    var body: some View {
        if let url = AuthLinks.privacy {
            let policy = Text(store.text("Privacy policy", "ကိုယ်ရေးအချက်အလက်မူဝါဒ"))
                .foregroundStyle(PP.Color.forest)
                .underline()
            let sentence = store.text("Your entries stay private to your account.",
                                      "သင့်စာရင်းတွေကို သင့်အကောင့်ကပဲ မြင်နိုင်ပါတယ်။")
            Link(destination: url) {
                Group {
                    if showsSentence { Text("\(sentence) \(policy)") } else { policy }
                }
                .ppText(.caption, color: PP.Color.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: PP.Size.touch)
                .contentShape(Rectangle())
            }
            .accessibilityHint(store.text("Opens in your browser", "ဘရောက်ဇာတွင် ဖွင့်မည်"))
        }
    }
}

/// The 44pt display line of Welcome. The theme has no style this size, so the face is looked up here the
/// same way the theme does it: the display family when it is bundled, the system serif otherwise.
struct AuthDisplayTitle: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.locale) private var locale
    var size: CGFloat = 44

    func body(content: Content) -> some View {
        let burmese = locale.isBurmese
        content
            .font(font(burmese: burmese))
            .tracking(burmese ? 0 : -0.02 * size)
            .lineSpacing(burmese ? 6 : 0)
            .foregroundStyle(PP.Color.ink)
    }

    private func font(burmese: Bool) -> Font {
        if burmese { return PP.Font.font(.largeTitle, burmese: true, typeSize: typeSize) }
        if let name = Self.displayFace {
            return .custom(name, size: size, relativeTo: .largeTitle).weight(.medium)
        }
        return .system(size: PP.Font.scaled(size, relativeTo: .largeTitle, typeSize: typeSize),
                       weight: .medium, design: .serif)
    }

    /// The registered upright display face nearest to medium weight, or `nil` while the file is not bundled.
    private static let displayFace: String? = {
        guard PP.Font.isCustom(.display) else { return nil }
        var best: (name: String, distance: CGFloat)?
        for family in UIFont.familyNames where family.hasPrefix("Fraunces") {
            for name in UIFont.fontNames(forFamilyName: family) {
                guard let font = UIFont(name: name, size: 17) else { continue }
                let descriptor = font.fontDescriptor
                if descriptor.symbolicTraits.contains(.traitItalic) { continue }
                let traits = descriptor.object(forKey: .traits) as? [UIFontDescriptor.TraitKey: Any]
                let weight = (traits?[.weight] as? NSNumber).map { CGFloat(truncating: $0) } ?? 0
                let distance = abs(weight - UIFont.Weight.medium.rawValue)
                if distance < (best?.distance ?? .infinity) { best = (name, distance) }
            }
        }
        return best?.name
    }()
}

/// One row of the account card: a mono label in an 88pt slot, the field, and an optional accessory.
/// At accessibility text sizes the label moves above the field.
struct AuthFieldRow<Field: View, Trailing: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    private let label: String
    private let showsDivider: Bool
    private let field: Field
    private let trailing: Trailing

    init(_ label: String, showsDivider: Bool = true,
         @ViewBuilder field: () -> Field, @ViewBuilder trailing: () -> Trailing) {
        self.label = label
        self.showsDivider = showsDivider
        self.field = field()
        self.trailing = trailing()
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 4) {
                        MonoLabel(label).accessibilityHidden(true)
                        HStack(spacing: 8) { field.frame(maxWidth: .infinity, alignment: .leading); trailing }
                    }
                    .padding(.vertical, 12)
                } else {
                    HStack(spacing: 0) {
                        MonoLabel(label)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(width: 88, alignment: .leading)
                            .accessibilityHidden(true)
                        field.frame(maxWidth: .infinity, alignment: .leading)
                        trailing
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: PP.Size.labeledRow, alignment: .leading)
            if showsDivider { PPDivider() }
        }
    }
}

extension AuthFieldRow where Trailing == EmptyView {
    init(_ label: String, showsDivider: Bool = true, @ViewBuilder field: () -> Field) {
        self.init(label, showsDivider: showsDivider, field: field, trailing: { EmptyView() })
    }
}

/// "STEP 1 OF 2" with one bar per step, filled up to the current one.
struct AuthStepIndicator: View {
    @EnvironmentObject private var store: AppStore
    let step: Int
    let total: Int

    var body: some View {
        HStack(spacing: 10) {
            MonoLabel(title)
            HStack(spacing: 4) {
                ForEach(1...max(total, 1), id: \.self) { index in
                    Capsule().fill(index <= step ? PP.Color.forest : PP.Color.paperDeep).frame(width: 24, height: 4)
                }
            }
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        let english = "Step \(step) of \(total)"
        let burmese = "အဆင့် \(step) / \(total)"
        guard store.myanmarDigits else { return store.text(english, burmese) }
        return store.text(english, burmese).myanmarDigits
    }
}

extension String {
    /// The same text with Latin digits drawn as Myanmar digits.
    var myanmarDigits: String {
        String(unicodeScalars.map { scalar -> Character in
            guard (48...57).contains(scalar.value), let digit = UnicodeScalar(scalar.value - 48 + 0x1040) else {
                return Character(scalar)
            }
            return Character(digit)
        })
    }
}

#Preview {
    VStack(alignment: .leading, spacing: 20) {
        AuthBrandMark()
        Text("Know where your kyat goes.").modifier(AuthDisplayTitle())
        PPCard {
            AuthFieldRow("Email") { Text("thiri.aung@gmail.com").ppText(.body) }
            AuthFieldRow("Password", showsDivider: false) { Text("••••••••").ppText(.body) } trailing: {
                Image(systemName: "eye").foregroundStyle(PP.Color.muted)
            }
        }
    }
    .padding(20)
    .background(PP.Color.paper)
}
