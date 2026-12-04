import Foundation
import PocketPeekCore

/// Display helpers every screen shares. Ported unchanged from the old UI so names and Burmese copy stay the same.
extension AppStore {
    /// The visible name of a category: built-in ones are translated, the account's own are shown as typed.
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

    /// The locale for dates and numbers: app language plus the Myanmar digits setting. The root puts it in the
    /// environment, where `ppText` and the components read the language from.
    var displayLocale: Locale {
        let region = language == "my" ? "my_MM" : "en_US"
        return Locale(identifier: region + (myanmarDigits ? "@numbers=mymr" : "@numbers=latn"))
    }

    /// "December 2026" (or "December") for a `yyyy-MM` month, in the app language.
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
