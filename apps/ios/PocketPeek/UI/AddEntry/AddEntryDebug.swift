import SwiftUI
import UIKit
import PocketPeekCore

/// A state the debug gallery asked one of the Add entry screens to show (`-ui-screen editor-max` gives "max").
///
/// Always `nil` in release builds and in a normal launch. While a state is forced the screens do not read or
/// write drafts, so gallery launches never change the real draft files.
enum AddEntryForced {
    static let state: String? = {
        #if DEBUG
        guard let name = DebugGallery.requestedScreen?.rawValue else { return nil }
        for prefix in ["editor-", "voice-", "scan-", "review-"] where name.hasPrefix(prefix) {
            return String(name.dropFirst(prefix.count))
        }
        #endif
        return nil
    }()

    /// The forced state when it belongs to the given screen family ("voice", "scan").
    static func state(for family: String) -> String? {
        #if DEBUG
        if DebugGallery.requestedScreen?.rawValue.hasPrefix(family + "-") == true { return state }
        #endif
        return nil
    }
}

#if DEBUG
/// Sample drafts and screens for the Add entry gallery states (see `DebugGallery.Screen`).
@MainActor
enum AddEntryDebug {
    /// The first screen of the Add entry sheet for a gallery state, or `nil` when the state is not one of the
    /// editor, voice or scan states that open through the router.
    static func mode(_ screen: DebugGallery.Screen) -> AddEntryMode? {
        let name = screen.rawValue
        if name == "editor-edit" { return nil }
        if name.hasPrefix("editor-") { return .manual }
        if name.hasPrefix("voice-") { return .voice }
        if name.hasPrefix("scan-") { return .scan }
        return nil
    }

    static func type(_ screen: DebugGallery.Screen) -> TransactionType {
        screen == .editorIncome ? .income : .expense
    }

    /// The saved rows a gallery state edits: one entry, or every row of the largest receipt.
    static func editingRows(_ screen: DebugGallery.Screen, store: AppStore) -> [TransactionDTO]? {
        switch screen {
        case .editorEdit:
            let rows = store.transactions
            let row = rows.first { $0.type == .expense && $0.receiptId == nil && !($0.transcript ?? "").isEmpty }
                ?? rows.first { $0.type == .expense && $0.receiptId == nil } ?? rows.first
            return row.map { [$0] }
        case .reviewReceipt:
            let id = DebugSamples.receiptID(store)
            let rows = store.transactions.filter { $0.receiptId == id }
            return rows.isEmpty ? nil : rows
        default:
            return nil
        }
    }

    static func isReview(_ screen: DebugGallery.Screen) -> Bool {
        screen.rawValue.hasPrefix("review-") && screen != .reviewReceipt
    }

    // MARK: Editor drafts

    static func editorDraft(type: TransactionType, store: AppStore) -> EntryDraft? {
        guard let state = AddEntryForced.state(for: "editor") else { return nil }
        let category = store.categories.contains("Food and Drink Item") ? "Food and Drink Item" : store.categories.first ?? "Other"
        let longest = store.categories.filter { $0 != "Income" }.max { $0.utf16.count < $1.utf16.count } ?? category
        if type == .income, state != "income" { return EntryDraft(type: .income, category: category) }
        switch state {
        case "max":
            return EntryDraft(type: .expense, amount: String(Finance.maxKyat), category: category, description: "Land deposit")
        case "empty":
            return EntryDraft(type: .expense, category: category)
        case "long":
            let text = Finance.apiPrefix(String(repeating: "KPay-0019-2026-REFERENCE-00351349453212005976140179 lunch with the whole family ", count: 4), maxUTF16: 200)
            return EntryDraft(type: .expense, amount: "128500", category: longest, description: text)
        case "burmese":
            let text = Finance.apiPrefix(String(repeating: "မိသားစုအတွက် အိမ်သုံးပစ္စည်းများနှင့် ဆေးဝါးဝယ်ယူခြင်း ", count: 6), maxUTF16: 200)
            return EntryDraft(type: .expense, amount: "45000", category: longest, description: text)
        case "income":
            return EntryDraft(type: .income, amount: "850000", category: category, description: store.text("Salary", "လစာ"))
        case "restored":
            return EntryDraft(type: .expense, amount: "3500", category: category, description: "Mohinga",
                              date: EntryDates.yesterday)
        case "items":
            return EntryDraft(type: .expense, amount: "24800", category: "Groceries", description: "City Mart", items: [
                EntryItem(name: "Rice 5 kg", quantity: 1, unitPrice: 12_500),
                EntryItem(name: "Cooking oil", quantity: 999, unitPrice: 5_900),
                EntryItem(name: "Paracetamol", quantity: 2, unitPrice: 0)
            ])
        default:
            return nil
        }
    }

    // MARK: Review screens

    static func reviewScreen(_ screen: DebugGallery.Screen, store: AppStore, owner: String) -> some View {
        let today = Finance.date()
        let result: ScanResult
        var transcript: String?
        var source = TransactionSource.scan
        switch screen {
        case .reviewOne:
            result = ScanResult(kind: "receipt", currency: "MMK", merchant: "Shwe Pu Zun", date: today, total: 4_500, entries: [
                DraftEntry(type: .expense, amount: 4_500, category: "Food and Drink Item", description: "Shwe Pu Zun", date: today,
                           items: [ScanItem(name: "Faluda", amount: 4_500, quantity: 1, unitPrice: 4_500)])
            ])
        case .reviewEmpty:
            result = ScanResult(kind: "receipt", currency: "MMK", merchant: "City Mart", date: today, total: 0, entries: [])
        case .reviewMismatch:
            result = ScanResult(kind: "receipt", currency: "MMK", merchant: "City Mart", date: today, total: 30_000, entries: [
                DraftEntry(type: .expense, amount: 18_400, category: "Groceries", description: "City Mart", date: today, dateGuessed: true, items: [
                    ScanItem(name: "Rice 5 kg", amount: 12_500, quantity: 1, unitPrice: 12_500),
                    ScanItem(name: "Cooking oil", amount: 5_900, quantity: 1, unitPrice: 5_900)
                ]),
                DraftEntry(type: .expense, amount: 6_400, category: "Health", description: "City Mart", date: today, items: [
                    ScanItem(name: "Paracetamol", amount: 6_400, quantity: 2, unitPrice: 3_200)
                ])
            ])
        case .reviewLimits:
            let long = Finance.apiPrefix(String(repeating: "ရွှေပဲခူးဆန်အိတ်ကြီး Premium Paw San Hmwe rice ", count: 4), maxUTF16: 120)
            result = ScanResult(kind: "receipt", currency: "MMK", merchant: "ရန်ကုန် အထွေထွေဆိုင်", date: today,
                                total: Double(Finance.maxKyat), entries: [
                DraftEntry(type: .expense, amount: Double(Finance.maxKyat - 5_900), category: "Groceries", description: "Market", date: today, items: [
                    ScanItem(name: long, amount: 12_500, quantity: 1, unitPrice: 12_500),
                    ScanItem(name: "Cooking oil", amount: 5_894_100, quantity: 999, unitPrice: 5_900),
                    ScanItem(name: "Free sample", amount: 0, quantity: 1, unitPrice: 0),
                    ScanItem(name: "Gold bar", amount: Finance.maxKyat, quantity: 999, unitPrice: Finance.maxKyat)
                ]),
                DraftEntry(type: .expense, amount: 5_900, category: "Health", description: "Market", date: today, items: [
                    ScanItem(name: "ပါရာစီတမော", amount: 5_900, quantity: 1, unitPrice: 5_900)
                ])
            ])
        case .reviewPayment:
            result = ScanResult(kind: "payment", currency: "MMK", merchant: "KPay", date: today, total: 15_000, entries: [
                DraftEntry(type: .expense, amount: 15_000, category: "Transport", description: "Transfer to Ko Aung", date: today, reference: "01003451")
            ])
        case .reviewHistory:
            result = ScanResult(kind: "history", currency: "MMK", merchant: "KPay", date: today, entries: [
                DraftEntry(type: .expense, amount: 15_000, category: "Transport", description: "Transfer to Ko Aung", date: today),
                DraftEntry(type: .income, amount: 250_000, category: "Income", description: "Received from Daw Mya", date: EntryDates.yesterday, dateGuessed: true),
                DraftEntry(type: .expense, amount: 4_500, category: "Food and Drink Item", description: "Shwe Pu Zun", date: EntryDates.yesterday)
            ])
        case .reviewVoice:
            source = .voice
            transcript = "ဒီနေ့ ကော်ဖီ သုံးထောင်၊ တက္ကစီ ငါးထောင်"
            result = ScanResult(kind: "voice", entries: [
                DraftEntry(type: .expense, amount: 3_000, category: "Food and Drink Item", description: "ကော်ဖီ", date: today),
                DraftEntry(type: .expense, amount: 5_000, category: "Transport", description: "တက္ကစီ", date: today, dateGuessed: true)
            ])
        default:
            // review-100, review-saved: the fixture's largest receipt (100 items with `-overview-data stress`).
            result = DebugSamples.scanResult(store)
        }
        return NavigationStack {
            if source == .voice {
                ReviewDraftScreen(entries: result.entries, source: .voice, owner: owner, transcript: transcript)
            } else {
                ReviewDraftContent(original: result.entries, source: .scan, owner: owner, receipt: result,
                                   image: screen == .reviewOne ? sampleReceipt : nil, onRetake: {})
            }
        }
        .presentationDetents([.large])
    }

    // MARK: Samples

    /// A drawn stand-in for a receipt photo.
    static let sampleReceipt: Data = {
        let size = CGSize(width: 600, height: 900)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            UIColor(white: 0.97, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let title = [NSAttributedString.Key.font: UIFont.monospacedSystemFont(ofSize: 34, weight: .bold),
                         .foregroundColor: UIColor.black]
            let line = [NSAttributedString.Key.font: UIFont.monospacedSystemFont(ofSize: 24, weight: .regular),
                        .foregroundColor: UIColor.darkGray]
            ("CITY MART" as NSString).draw(at: CGPoint(x: 200, y: 60), withAttributes: title)
            let rows = ["Rice 5 kg          12,500", "Cooking oil         5,900", "Paracetamol x2      6,400",
                        "--------------------------", "TOTAL              24,800", "", "Thank you"]
            for (index, row) in rows.enumerated() {
                (row as NSString).draw(at: CGPoint(x: 90, y: 180 + CGFloat(index) * 56), withAttributes: line)
            }
        }
        return image.jpegData(compressionQuality: 0.8) ?? Data()
    }()

    static let voiceWords = "ဒီနေ့ ကော်ဖီ သုံးထောင်"
}
#endif
