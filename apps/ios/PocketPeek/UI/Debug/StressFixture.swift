#if DEBUG
import Foundation
import PocketPeekCore

/// The `stress` design-lab data set: the largest and longest values the services accept, to break layouts early.
///
/// Select it with `-demo -design-lab -overview-data stress`. It holds amounts at and near `Finance.maxKyat`,
/// 200-unit descriptions, 60-unit category names, Burmese text, a receipt with 100 long-named items, a receipt
/// split over three categories, a zero-budget and a massively over-budget category, more than 30 categories,
/// and a month (two months ago) with exactly one entry.
enum StressFixture {
    static let zeroBudget = "Zero budget"
    static let tinyBudget = "Tiny budget"
    static let hundredItemReceipt = "3f0d3c0e-6a52-4a3b-9c1d-5b7e2f4a9c10"
    static let splitReceipt = "7b1e9a44-2c0f-4d6e-8a35-0c9d1e2f3a4b"

    static var longBurmeseCategory: String {
        Finance.apiPrefix("မိသားစုအတွက်လစဉ်အသုံးစရိတ်နှင့်အိမ်သုံးပစ္စည်းဝယ်ယူမှုများ", maxUTF16: 60)
    }

    static var longLatinCategory: String {
        Finance.apiPrefix("Household-maintenance-and-neighbourhood-association-contributions", maxUTF16: 60)
    }

    /// 26 extra names on top of the 8 built-in ones.
    static var extraCategories: [String] {
        [longBurmeseCategory, longLatinCategory, zeroBudget, tinyBudget,
         "ကျောင်းစရိတ်", "အလှူ", "ဖုန်းဘေလ်", "ဆေးဝါး", "Education", "Shopping", "Gifts", "Savings", "Pets", "Travel",
         "Phone", "Internet", "Insurance", "Repairs", "Clothes", "Beauty", "Sports", "Books", "Charity", "Taxes",
         "Childcare", "Coffee"]
    }

    static var plan: MonthPlan {
        var shares = [
            Budget(category: tinyBudget, limit: 1_000),
            Budget(category: zeroBudget, limit: 0),
            Budget(category: longBurmeseCategory, limit: Double(Finance.maxKyat / 2)),
            Budget(category: longLatinCategory, limit: 1),
            Budget(category: "Groceries", limit: 160_000),
            Budget(category: "Food and Drink Item", limit: 95_000),
            Budget(category: "Transport", limit: 70_000)
        ]
        shares += extraCategories.dropFirst(4).enumerated().map { index, name in
            Budget(category: name, limit: Double((index + 1) * 12_500))
        }
        return MonthPlan(month: Finance.month(), newMoney: Double(Finance.maxKyat - 1_000_000),
                         carriedOver: 1_000_000, shares: shares)
    }

    static var rows: [TransactionInput] {
        let today = Finance.date()
        let month = Finance.month()
        let previous = monthBefore(month)
        let lonely = monthBefore(previous)
        let burmese200 = Finance.apiPrefix(String(repeating: "မိသားစုအတွက် အိမ်သုံးပစ္စည်းများနှင့် ဆေးဝါးဝယ်ယူခြင်း ", count: 6), maxUTF16: 200)
        let latin200 = Finance.apiPrefix(String(repeating: "KPay-0019-2026-REFERENCE-00351349453212005976140179-", count: 5), maxUTF16: 200)
        let merchant100 = Finance.apiPrefix(String(repeating: "ရန်ကုန်မြို့လယ်ရှိမိသားစုပိုင်အထွေထွေဆိုင်", count: 3), maxUTF16: 100)

        var rows: [TransactionInput] = [
            .init(type: .income, amount: Finance.maxKyat, category: "Income", description: "Salary", date: today),
            .init(type: .income, amount: Finance.maxKyat - 1, category: "Income", description: burmese200, date: today),
            .init(type: .expense, amount: Finance.maxKyat, category: longBurmeseCategory, description: burmese200, date: today),
            .init(type: .expense, amount: Finance.maxKyat - 1, category: longLatinCategory, description: latin200, date: today),
            .init(type: .expense, amount: 987_654_321_000, category: tinyBudget, description: "Far over a 1,000 Ks budget", date: today),
            .init(type: .expense, amount: 5_000, category: zeroBudget, description: "Spending against a zero budget", date: today),
            .init(type: .expense, amount: 1, category: "Other", description: "ရေ", date: today),
            .init(type: .expense, amount: 3_500, category: "Food and Drink Item", description: "ရွှေလီမှာ နေ့လယ်စာ", date: today, source: .voice,
                  transcript: "ရွှေလီမှာ နေ့လယ်စာ သုံးထောင့်ငါးရာ"),
            // The only entry of its month.
            .init(type: .expense, amount: 42_000, category: "Utilities", description: "Only entry this month", date: lonely + "-15")
        ]

        // One receipt, one entry, 100 items with 120-unit names.
        let itemNameSuffix = String(repeating: "ထမင်းနှင့်ဟင်း အထူးပွဲကြီး extra large family set ", count: 4)
        let items: [EntryItem] = (1...100).map { index in
            let name = Finance.apiPrefix(String(format: "%03d ", index) + itemNameSuffix, maxUTF16: 120)
            let quantity = index % 7 == 0 ? 999 : index % 5 + 1
            let unitPrice = Int64(index) * 350
            return EntryItem(name: name, quantity: quantity, unitPrice: unitPrice)
        }
        rows.append(.init(type: .expense, amount: entryItemTotal(items) ?? 1, category: "Groceries", description: merchant100,
                          date: today, source: .scan, receiptId: hundredItemReceipt, merchant: merchant100, items: items))

        // One receipt split over three categories.
        for (category, amount, name) in [("Groceries", Int64(18_400), "Rice 5 kg"), ("Health", 6_200, "Paracetamol"), ("Other", 1_200, "Plastic bag")] {
            rows.append(.init(type: .expense, amount: amount, category: category, description: "City Mart", date: today, source: .scan,
                              receiptId: splitReceipt, merchant: "City Mart", items: [EntryItem(name: name, unitPrice: amount)]))
        }

        // Every category has spending, this month and last, so plans, averages and pickers are all full.
        let names = Finance.builtInCategories + extraCategories.dropFirst(4)
        for (index, name) in names.enumerated() {
            rows.append(.init(type: .expense, amount: Int64((index + 1) * 2_750), category: name,
                              description: index % 3 == 0 ? "ဈေးဝယ် \(index + 1)" : "Purchase \(index + 1)",
                              date: index % 2 == 0 ? today : month + "-01"))
            rows.append(.init(type: .expense, amount: Int64((index + 1) * 1_900), category: name,
                              description: "Last month \(index + 1)", date: previous + String(format: "-%02d", index % 27 + 1)))
        }
        return rows
    }

    private static func monthBefore(_ month: String) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let parts = month.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2,
              let start = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: 1)),
              let before = calendar.date(byAdding: .month, value: -1, to: start) else { return month }
        let components = calendar.dateComponents([.year, .month], from: before)
        return String(format: "%04d-%02d", components.year ?? 2000, components.month ?? 1)
    }
}
#endif
