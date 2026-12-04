import SwiftUI
import PocketPeekCore

/// A kyat amount: the number in the display font, the "Ks" unit smaller and Muted. Never wraps; shrinks to fit.
///
/// Pass the string from `store.money(_:)` (it already groups digits and handles Myanmar digits).
struct MoneyText: View {
    enum Variant { case hero, large, row, inline }
    enum Role { case ink, income, clay }

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.locale) private var locale
    private let formatted: String
    private let variant: Variant
    private let role: Role
    private let plus: Bool
    private let spokenLabel: String?

    /// - Parameters:
    ///   - formatted: the output of `store.money(_:)`, such as "3,500 Ks".
    ///   - plus: show a leading "+". Defaults to on for `.income`.
    ///   - spokenLabel: replaces the default VoiceOver label ("3,500 kyat").
    init(_ formatted: String, variant: Variant = .row, role: Role = .ink, plus: Bool? = nil, spokenLabel: String? = nil) {
        self.formatted = formatted
        self.variant = variant
        self.role = role
        self.plus = plus ?? (role == .income)
        self.spokenLabel = spokenLabel
    }

    /// Splits "3,500 Ks" into the number and its unit. A string without the unit comes back whole.
    static func split(_ formatted: String) -> (number: String, unit: String) {
        guard formatted.hasSuffix(" Ks") else { return (formatted, "") }
        return (String(formatted.dropLast(3)), "Ks")
    }

    private var numberStyle: PP.TextStyle {
        switch variant {
        case .hero: .heroMoney
        case .large: .largeTitle
        case .row: .rowMoney
        case .inline: .inlineMoney
        }
    }

    private var unitStyle: PP.TextStyle {
        switch variant {
        case .hero: .heroUnit
        case .large: .rowMoney
        case .row, .inline: .rowUnit
        }
    }

    private var color: Color {
        switch role {
        case .ink: PP.Color.ink
        case .income: PP.Color.forest
        case .clay: PP.Color.clay
        }
    }

    private var minimumScale: CGFloat {
        switch variant {
        case .hero: 0.3
        case .large: 0.4
        case .row: 0.5
        case .inline: 0.6
        }
    }

    var body: some View {
        let parts = Self.split(formatted)
        // Myanmar digits are not in the display face: draw them in Padauk.
        let burmese = parts.number.hasMyanmarScript
        let number = Text((plus ? "+" : "") + parts.number)
            .font(PP.Font.font(numberStyle, burmese: burmese, typeSize: typeSize))
            .tracking(burmese ? 0 : numberStyle.tracking)
            .foregroundStyle(color)
        let gap = variant == .hero ? "\u{2009}" : ""
        let unit = Text(parts.unit.isEmpty ? "" : "\u{00A0}" + gap + parts.unit)
            .font(PP.Font.font(unitStyle, typeSize: typeSize))
            .foregroundStyle(PP.Color.muted)
        Text("\(number)\(unit)")
            .lineLimit(1)
            .minimumScaleFactor(minimumScale)
            .accessibilityLabel(spokenLabel ?? defaultSpokenLabel(parts.number))
    }

    private func defaultSpokenLabel(_ number: String) -> String {
        let sign = plus ? "+" : ""
        return locale.isBurmese ? "\(sign)\(number) ကျပ်" : "\(sign)\(number) kyat"
    }
}

#Preview {
    VStack(alignment: .leading, spacing: 16) {
        MoneyText("412,500 Ks", variant: .hero)
        MoneyText(Finance.formatKyat(Finance.maxKyat), variant: .hero)
        MoneyText("1,250,000 Ks", variant: .large)
        MoneyText("3,500 Ks")
        MoneyText("1,250,000 Ks", role: .income)
        MoneyText("−12,000 Ks", role: .clay)
        MoneyText("၃,၅၀၀ Ks")
        MoneyText("400 Ks", variant: .inline)
    }
    .padding(20)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(PP.Color.paper)
}
