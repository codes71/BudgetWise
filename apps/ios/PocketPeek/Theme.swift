import SwiftUI

enum PeekTheme {
    static let forest = Color(hex: 0x143429)
    static let sage = Color(hex: 0x6CB299)
    static let coral = Color(hex: 0xE76E50)
    static let accent = adaptive(0x26644E, 0x9DD8BE)
    static let ground = adaptive(0xF3FCF8, 0x17191C)
    static let surface = adaptive(0xFFFFFF, 0x212427)
    static let raised = adaptive(0xE7F1EC, 0x2B2E32)
    static let ink = adaptive(0x030712, 0xF9FAFB)
    static let muted = adaptive(0x3F4945, 0xBCC5C1)
    static let line = adaptive(0xE5E7EB, 0x2F3338)
    static let outline = adaptive(0xC5D1CB, 0x4A4F56)
    static let wash = adaptive(0xE2F4EC, 0x1F4037)
    static let balancePaper = adaptive(0xE0EDDA, 0x253D30)
    static let coralText = adaptive(0x9C351C, 0xF08E75)
    static let onAccent = adaptive(0xFFFFFF, 0x102D22)
    static let chartCoral = adaptive(0xE76E50, 0xF08E75)

    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let value = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((value >> 16) & 255) / 255,
                           green: CGFloat((value >> 8) & 255) / 255,
                           blue: CGFloat(value & 255) / 255, alpha: 1)
        })
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 255) / 255,
                  green: Double((hex >> 8) & 255) / 255,
                  blue: Double(hex & 255) / 255)
    }
}

struct PeekButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline)
            .frame(maxWidth: .infinity, minHeight: 48).padding(.horizontal, 12)
            .foregroundStyle(enabled ? Color.white : PeekTheme.muted)
            .background(enabled ? PeekTheme.forest : PeekTheme.raised, in: RoundedRectangle(cornerRadius: 16))
            .opacity(configuration.isPressed ? 0.78 : 1)
    }
}

struct PeekCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 14) { content }
            .padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(PeekTheme.surface, in: RoundedRectangle(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(PeekTheme.line, lineWidth: 1) }
    }
}

struct NoticeView: View {
    let message: String
    var body: some View {
        Label { Text(message).fixedSize(horizontal: false, vertical: true) } icon: {
            Image(systemName: "info.circle").foregroundStyle(PeekTheme.accent)
        }
        .font(.subheadline).foregroundStyle(PeekTheme.ink).padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PeekTheme.surface, in: RoundedRectangle(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(PeekTheme.line) }
    }
}

struct BrandMark: View {
    var size: CGFloat = 56
    var body: some View {
        Image("FoldedPocket").resizable().scaledToFit()
            .frame(width: size, height: size).accessibilityHidden(true)
    }
}

func categorySymbol(_ category: String) -> String {
    switch category.lowercased() {
    case "food", "groceries": return "fork.knife"
    case "transport": return "bus"
    case "shopping": return "bag"
    case "health": return "cross.case"
    case "education": return "book"
    case "home", "rent", "utilities": return "house"
    case "income": return "arrow.down.left"
    default: return "square.grid.2x2"
    }
}

extension AppStore {
    func journalFont(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {

        let size: CGFloat
        switch style {
        case .largeTitle: size = 30
        case .title: size = 27
        case .title2: size = 24
        case .title3: size = 21
        case .headline, .body: size = 17
        case .callout: size = 16
        case .subheadline: size = 15
        case .footnote: size = 13
        default: size = 12
        }
        return ledgerFont(size: size, weight: weight, relativeTo: style)
    }

    func ledgerFont(size: CGFloat, weight: Font.Weight, relativeTo style: Font.TextStyle) -> Font {
        if language == "my" { return .custom(weight == .regular ? "Padauk" : "Padauk-Bold", size: size, relativeTo: style) }
        return .custom("SchibstedGrotesk-Regular", size: size, relativeTo: style).weight(weight)
    }

    func categoryTitle(_ category: String) -> String {
        switch category {
        case "Groceries": return text(category, "ကုန်စုံ")
        case "Utilities": return text(category, "ရေမီးဖိုး")
        case "Entertainment": return text(category, "ဖျော်ဖြေရေး")
        case "Transport": return text(category, "သွားလာရေး")
        case "Housing": return text(category, "အိမ်ရာ")
        case "Health": return text(category, "ကျန်းမာရေး")
        case "Food and Drink Item": return text("Food and Drink", "အစားအသောက်")
        case "Other": return text(category, "အခြား")
        case "Income": return text(category, "ဝင်ငွေ")
        default: return category
        }
    }

    var displayLocale: Locale {
        let region = language == "my" ? "my_MM" : "en_US"
        return Locale(identifier: region + (myanmarDigits ? "@numbers=mymr" : "@numbers=latn"))
    }

    func monthTitle(_ month: String, includeYear: Bool = true) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        guard let date = formatter.date(from: month + "-01") else { return month }
        formatter.locale = displayLocale
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.setLocalizedDateFormatFromTemplate(includeYear ? "LLLL yyyy" : "LLLL")
        return formatter.string(from: date)
    }
}

struct PeekCategoryBadge: View {
    @Environment(\.colorScheme) private var scheme
    let category: String

    private var style: (icon: String, light: UInt32, dark: UInt32) {
        switch category.lowercased() {
        case "groceries": ("PocketShopping", 0x1D6544, 0x9FDCC0)
        case "transport": ("PocketTransport", 0x2C5679, 0xA9C9E6)
        case "food", "food and drink item": ("PocketFood", 0x93331B, 0xF8C3B4)
        case "home", "housing", "rent": ("PocketHome", 0x6E4226, 0xE8C3A6)
        case "health": ("PocketHealth", 0x932A47, 0xF4B3C3)
        case "education": ("PocketEducation", 0x55398F, 0xCDB9F2)
        case "income": ("PocketIncome", 0x3D5A12, 0xC5E0A0)
        default: ("", 0x3F4945, 0x9CA3AF)
        }
    }

    var body: some View {
        let tone = style
        Group {
            if tone.icon.isEmpty { Image(systemName: categorySymbol(category)).font(.system(size: 17)) }
            else { Image(tone.icon).resizable().scaledToFit().frame(width: 18, height: 18) }
        }
        .foregroundStyle(Color(hex: scheme == .dark ? tone.dark : tone.light))
        .frame(width: 38, height: 38)
        .background(scheme == .dark ? Color.clear : PeekTheme.surface, in: Circle())
        .overlay { Circle().strokeBorder(PeekTheme.line) }
        .accessibilityHidden(true)
    }
}
