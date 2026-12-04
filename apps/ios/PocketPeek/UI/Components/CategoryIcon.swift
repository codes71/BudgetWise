import SwiftUI

/// Maps a category name to an SF Symbol. The asset catalog holds no `Pocket*` icons, so every icon is a symbol.
enum CategoryIcon {
    /// The symbol for a category. Unknown and user-made names get a neutral grid.
    static func symbol(for category: String) -> String {
        let name = category.lowercased()
        func has(_ words: String...) -> Bool { words.contains { name.contains($0) } }
        if has("income", "salary", "ဝင်ငွေ", "လစာ") { return "arrow.down" }
        if has("grocer", "market", "ကုန်စုံ", "ဈေး") { return "basket" }
        if has("food", "drink", "lunch", "dinner", "tea", "coffee", "အစား", "လက်ဖက်") { return "cup.and.saucer" }
        if has("transport", "bus", "taxi", "fuel", "ride", "သွားလာ", "ကား") { return "bus" }
        if has("utilit", "bill", "electric", "internet", "phone", "ရေမီး", "မီတာ") { return "bolt" }
        if has("hous", "home", "rent", "အိမ်") { return "house" }
        if has("health", "medic", "clinic", "pharm", "ကျန်းမာ", "ဆေး") { return "cross.case" }
        if has("entertain", "fun", "movie", "game", "ဖျော်ဖြေ") { return "ticket" }
        if has("educat", "school", "book", "ပညာ", "ကျောင်း") { return "book" }
        if has("shop", "cloth", "ဝယ်", "အဝတ်") { return "bag" }
        if has("gift", "donat", "လက်ဆောင်", "အလှူ") { return "gift" }
        if has("sav", "စု") { return "banknote" }
        if has("everything else", "ကျန်တာ") { return "ellipsis" }
        return "square.grid.2x2"
    }

    /// The symbol for a scanned receipt that groups several entries.
    static let receipt = "scroll"
}

/// The 36pt rounded icon tile at the start of an entry row: Mint soft, or Mint for income.
struct CategoryIconTile: View {
    private let symbol: String
    private let highlighted: Bool

    /// - Parameter income: income rows use the stronger Mint tile with a down arrow.
    init(category: String, income: Bool = false) {
        symbol = income ? "arrow.down" : CategoryIcon.symbol(for: category)
        highlighted = income
    }

    init(systemImage: String, highlighted: Bool = false) {
        symbol = systemImage
        self.highlighted = highlighted
    }

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(PP.Color.forest)
            .frame(width: PP.Size.iconTile, height: PP.Size.iconTile)
            .background(highlighted ? PP.Color.mint : PP.Color.mintSoft,
                        in: RoundedRectangle(cornerRadius: PP.Radius.input, style: .continuous))
            .accessibilityHidden(true)
    }
}

#Preview {
    let names = ["Groceries", "Food and Drink Item", "Transport", "Utilities", "Housing", "Health",
                 "Entertainment", "Other", "မိသားစုအတွက်လစဉ်အသုံးစရိတ်"]
    return ChipFlow(spacing: 8) {
        ForEach(names, id: \.self) { CategoryIconTile(category: $0) }
        CategoryIconTile(category: "Income", income: true)
        CategoryIconTile(systemImage: CategoryIcon.receipt)
    }
    .padding(20)
    .background(PP.Color.card)
}
