#if DEBUG
import Foundation
import SwiftUI
import PocketPeekCore

/// Simulator-only receipt fixture. It never calls an AI provider or the production API.
enum DebugReceiptFixture {
    static var result: ScanResult {
        ScanResult(kind: "receipt", merchant: "Simulator Market", date: Finance.date(), total: 10_000, entries: [
            DraftEntry(type: .expense, amount: 5_000, category: "Groceries", description: "Rice", date: Finance.date(), dateGuessed: true, items: [ScanItem(name: "Rice", amount: 5_000, quantity: 2, unitPrice: 2_500)]),
            DraftEntry(type: .expense, amount: 3_000, category: "Other", description: "Soap", date: Finance.date(), dateGuessed: true, items: [ScanItem(name: "Soap", amount: 3_000, quantity: 1, unitPrice: 3_000)])
        ])
    }
}
/// A separate local ledger used for design review on the simulator.
enum DebugOverviewFixture {
    static var rows: [TransactionInput] {
        let month = Finance.month()
        let previous = Finance.month(Calendar(identifier: .gregorian).date(byAdding: .month, value: -1, to: Date()) ?? Date())
        let today = Finance.date()
        return [
            .init(type: .income, amount: 850_000, category: "Income", description: "Salary", date: today),
            .init(type: .expense, amount: 24_800, category: "Groceries", description: "Market groceries", date: today),
            .init(type: .expense, amount: 6_500, category: "Food and Drink Item", description: "Lunch and coffee", date: today),
            .init(type: .expense, amount: 3_200, category: "Transport", description: "Ride home", date: today),
            .init(type: .expense, amount: 18_500, category: "Groceries", description: "Pantry staples", date: previous + "-01"),
            .init(type: .expense, amount: 47_000, category: "Utilities", description: "Electricity", date: previous + "-06"),
            .init(type: .expense, amount: 12_800, category: "Food and Drink Item", description: "Lunch with friends", date: previous + "-10"),
            .init(type: .expense, amount: 26_000, category: "Groceries", description: "Weekly groceries", date: previous + "-15"),
            .init(type: .expense, amount: 31_000, category: "Transport", description: "Bus pass", date: previous + "-21"),
            .init(type: .expense, amount: 29_500, category: "Groceries", description: "Market groceries", date: previous + "-27"),
            .init(type: .expense, amount: 12_000, category: "Utilities", description: "Internet", date: month + "-01")
        ]
    }

    static var plan: MonthPlan {
        MonthPlan(month: Finance.month(), newMoney: 600_000, carriedOver: 0, shares: [
            .init(category: "Groceries", limit: 160_000),
            .init(category: "Food and Drink Item", limit: 95_000),
            .init(category: "Transport", limit: 70_000)
        ])
    }
}
enum OverviewDataFixture: String, CaseIterable {
    case demo, worst, empty, one, thousand

    var title: String {
        switch self {
        case .demo: return "Demo"
        case .worst: return "Worst case"
        case .empty: return "Empty"
        case .one: return "One entry"
        case .thousand: return "1,000 entries"
        }
    }

    static var launchSelection: Self {
        let args = ProcessInfo.processInfo.arguments
        if let index = args.firstIndex(of: "-overview-data"), index + 1 < args.count,
           let fixture = Self(rawValue: args[index + 1]) { return fixture }
        return UserDefaults.standard.string(forKey: "designLabData").flatMap(Self.init(rawValue:)) ?? .demo
    }

    private static var longCategory: String {
        Finance.apiPrefix("မိသားစုအတွက်လစဉ်အသုံးစရိတ်နှင့်အိမ်သုံးပစ္စည်းဝယ်ယူမှုများ", maxUTF16: 60)
    }

    var plan: MonthPlan? {
        switch self {
        case .empty, .one: return nil
        case .demo, .thousand: return DebugOverviewFixture.plan
        case .worst:
            return MonthPlan(month: Finance.month(), newMoney: Double(Finance.maxKyat), carriedOver: 0,
                             shares: [.init(category: Self.longCategory, limit: Double(Finance.maxKyat))])
        }
    }

    func rows() -> [TransactionInput] {
        let today = Finance.date()
        let rows: [TransactionInput]
        switch self {
        case .empty: return []
        case .demo: rows = DebugOverviewFixture.rows
        case .one:
            rows = [.init(type: .expense, amount: 1, category: "Groceries", description: "Tea", date: today)]
        case .worst:
            let name = Finance.apiPrefix(String(repeating: "မိသားစုအတွက် အိမ်သုံးပစ္စည်းများနှင့် ဆေးဝါးဝယ်ယူခြင်း ", count: 6), maxUTF16: 200)
            let merchant = Finance.apiPrefix(String(repeating: "ရန်ကုန်မြို့လယ်ရှိမိသားစုပိုင်အထွေထွေဆိုင်", count: 3), maxUTF16: 100)
            let receipt = "eef86bdb-511c-4da2-8379-c9c61700917f"
            rows = [
                .init(type: .expense, amount: Finance.maxKyat, category: Self.longCategory,
                      description: name, date: today, source: .scan, receiptId: receipt, merchant: merchant,
                      items: [.init(name: Finance.apiPrefix(name, maxUTF16: 120), unitPrice: Finance.maxKyat)]),
                .init(type: .income, amount: 1, category: "Income", description: name, date: today),
                .init(type: .income, amount: 1, category: "Income", description: "KPay-0019-2026-REFERENCE-00351349453212005976140179", date: today)
            ]
        case .thousand:
            let dates = (0..<90).map { day in
                Finance.date(Date().addingTimeInterval(-Double(day) * 86_400))
            }
            let purchases = [("Groceries", "Market groceries"), ("Transport", "Bus fare"), ("Food and Drink Item", "Afternoon tea")]
            rows = (0..<1_000).map { index in
                let purchase = purchases[index % purchases.count]
                return TransactionInput(type: .expense, amount: Int64((index % 73 + 1) * 250),
                                        category: purchase.0, description: purchase.1, date: dates[index % dates.count])
            }
        }
        // A relaunch after an interrupted seed can finish without duplicating rows.
        return rows.enumerated().map { index, input in
            var row = input
            row.clientId = String(format: "d8619e43-eafe-4ae5-955f-%012d", index)
            return row
        }
    }
}

struct DebugOverviewDataMenu: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        Menu {
            ForEach(OverviewDataFixture.allCases, id: \.self) { fixture in
                Button {
                    Task { await store.selectDesignData(fixture) }
                } label: {
                    if fixture == store.designData { Label(fixture.title, systemImage: "checkmark") }
                    else { Text(fixture.title) }
                }
                .accessibilityIdentifier("lab-data-" + fixture.rawValue)
            }
        } label: {
            Label(store.designData.title, systemImage: "cylinder.split.1x2").font(.caption)
                .frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel("Test data")
        .accessibilityValue(store.designData.title)
        .accessibilityIdentifier("lab-data-menu")
        .disabled(store.loadingDesignData)
    }
}
#endif
