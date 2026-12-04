import SwiftUI
import PocketPeekCore

/// 11 to 14 Add entry: hosts the editor, voice, scan and review screens in its own `NavigationStack`.
///
/// The camera and microphone buttons of the editor, and "Type" on the scan screen, swap the first screen
/// in place (`AddEntryActions.switchTo`); each screen keeps its own draft, so nothing typed is lost.
struct AddEntryFlow: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    /// Which screen opens first.
    let mode: AddEntryMode
    /// Empty for a new entry. One row edits that entry in the editor. Every row of a receipt edits the
    /// receipt in the review screen (pass them as `existingReceipt`).
    var editing: [TransactionDTO] = []
    /// Expense or Income for a new manual entry.
    var initialType: TransactionType = .expense
    @State private var current: AddEntryMode?

    var body: some View {
        NavigationStack { root }
            .environment(\.addEntryActions, AddEntryActions(
                close: { dismiss() },
                switchTo: editing.isEmpty ? { current = $0 } : nil))
            // A new account gets fresh screens: drafts and consent belong to one owner.
            .id(store.session?.user.id)
    }

    @ViewBuilder private var root: some View {
        if editing.count > 1 {
            receiptEditor
        } else {
            switch current ?? mode {
            case .manual: EntryEditorScreen(editing: editing.first, initialType: initialType)
            case .voice: VoiceEntryScreen()
            case .scan: ScanReceiptScreen()
            }
        }
    }

    /// Every row of one receipt, edited together in the review screen (the old "Edit receipt").
    private var receiptEditor: some View {
        let entries = editing.map { row in
            DraftEntry(type: row.type, amount: row.amount, category: row.category, description: row.description,
                       date: row.date, clientId: row.clientId,
                       items: row.items?.map { ScanItem(name: $0.name, amount: $0.amount, quantity: $0.quantity, unitPrice: $0.unitPrice) })
        }
        let result = ScanResult(kind: "receipt", merchant: editing.first?.merchant, date: editing.first?.date,
                                total: Double(store.amount(editing, type: .expense)), entries: entries)
        return ReviewDraftScreen(entries: entries, source: .scan, owner: store.session?.user.id ?? "",
                                 receipt: result, existingReceipt: editing, onSaved: { dismiss() })
    }
}

// MARK: Flow actions

/// What a screen inside the Add entry sheet can ask of the flow.
struct AddEntryActions {
    /// Closes the whole sheet. `nil` outside the flow: the screen falls back to `dismiss()`.
    var close: (() -> Void)?
    /// Swaps the first screen (editor, voice, scan). `nil` while editing a saved entry.
    var switchTo: ((AddEntryMode) -> Void)?
}

private struct AddEntryActionsKey: EnvironmentKey {
    static let defaultValue = AddEntryActions()
}

extension EnvironmentValues {
    var addEntryActions: AddEntryActions {
        get { self[AddEntryActionsKey.self] }
        set { self[AddEntryActionsKey.self] = newValue }
    }
}

// MARK: Dates

/// Entry dates are `yyyy-MM-dd` strings in Yangon time.
enum EntryDates {
    private static let yangon = TimeZone(identifier: "Asia/Yangon") ?? .current

    static func parse(_ value: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = yangon
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: value)
    }

    static var today: String { Finance.date() }

    static var yesterday: String {
        Finance.date((parse(today) ?? Date()).addingTimeInterval(-86_400))
    }

    /// "3 Dec 2026" in the display locale.
    static func medium(_ value: String, locale: Locale) -> String {
        guard let date = parse(value) else { return value }
        return date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale, timeZone: yangon))
    }

    /// "3 Dec" in the display locale.
    static func short(_ value: String, locale: Locale) -> String {
        guard let date = parse(value) else { return value }
        var style = Date.FormatStyle(locale: locale, timeZone: yangon)
        style = style.day().month(.abbreviated)
        return date.formatted(style)
    }
}

extension AppStore {
    /// "Today, 3 Dec", "Yesterday, 2 Dec" or "28 Nov 2026".
    func entryDateTitle(_ date: String) -> String {
        if date == EntryDates.today { return text("Today", "ဒီနေ့") + ", " + EntryDates.short(date, locale: displayLocale) }
        if date == EntryDates.yesterday { return text("Yesterday", "မနေ့က") + ", " + EntryDates.short(date, locale: displayLocale) }
        return EntryDates.medium(date, locale: displayLocale)
    }

    /// Every category an expense can take, with the current one kept even when the account no longer lists it.
    func entryCategoryChoices(including current: String) -> [String] {
        Array(Set(categories + [current])).filter { $0 != "Income" || $0 == current }.sorted()
    }

    /// A number in the app's digits (Myanmar digits when that setting is on).
    func entryCount(_ value: Int) -> String { value.formatted(.number.locale(displayLocale)) }
}

// MARK: Small shared pieces

/// The font of a text style without its line spacing. A multi-line `TextField` measures its height without
/// line spacing, so `ppText` there would cut the last line off.
private struct FieldTextModifier: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.locale) private var locale
    let style: PP.TextStyle
    let burmese: Bool?

    func body(content: Content) -> some View {
        content
            .font(PP.Font.font(style, burmese: burmese ?? locale.isBurmese, typeSize: typeSize))
            .foregroundStyle(PP.Color.ink)
    }
}

extension View {
    /// `ppText` for a `TextField` that grows over several lines.
    func ppFieldText(_ style: PP.TextStyle, burmese: Bool? = nil) -> some View {
        modifier(FieldTextModifier(style: style, burmese: burmese))
    }
}

/// The round white "more" button of a nav bar, opening a menu.
struct AddEntryMoreMenu<Items: View>: View {
    let label: String
    @ViewBuilder var items: Items

    var body: some View {
        Menu { items } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(PP.Color.forest)
                .frame(width: PP.Size.touch, height: PP.Size.touch)
                .background(PP.Color.card, in: Circle())
                .overlay { Circle().strokeBorder(PP.Color.line, lineWidth: 1) }
                .contentShape(Circle())
        }
        .accessibilityLabel(label)
    }
}

/// A small status pill inside a row ("Check the date", "Already saved").
struct AddEntryFlag: View {
    enum Tone { case warning, quiet }
    let title: String
    var tone: Tone = .warning

    var body: some View {
        Text(title)
            .ppText(.captionStrong, color: tone == .warning ? PP.Color.clay : PP.Color.muted)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(minHeight: 24)
            .background(tone == .warning ? PP.Color.claySoft : PP.Color.paperDeep, in: Capsule())
    }
}

/// A text field that edits a whole-kyat amount as plain digits, capped at `Finance.maxKyat`.
/// The bound string stays "" or Latin digits without leading zeros, so it never holds an invalid amount.
struct KyatDigitsField: View {
    @Binding var digits: String
    let placeholder: String
    let label: String

    var body: some View {
        TextField(placeholder, text: Binding(get: { digits }, set: { digits = Self.clean($0) }))
            .keyboardType(.numberPad)
            .ppText(.inlineMoney)
            .accessibilityLabel(label)
    }

    /// The keypad key ("0"..."9") for one typed character, reading Myanmar digits too; `nil` for anything else.
    static func digitKey(_ character: Character) -> String? {
        guard character.unicodeScalars.count == 1, let value = character.unicodeScalars.first?.value else { return nil }
        if (48...57).contains(value) { return String(value - 48) }
        if (0x1040...0x1049).contains(value) { return String(value - 0x1040) }
        return nil
    }

    /// Keeps digits only (Myanmar digits are read too), drops leading zeros and stops at the maximum.
    static func clean(_ text: String, maximum: Int64 = Finance.maxKyat) -> String {
        var result = ""
        for scalar in text.unicodeScalars {
            let value = scalar.value
            let digit: UInt32?
            if (48...57).contains(value) { digit = value - 48 }
            else if (0x1040...0x1049).contains(value) { digit = value - 0x1040 }
            else { digit = nil }
            guard let digit else { continue }
            if result.isEmpty, digit == 0 { continue }
            let candidate = result + String(digit)
            guard candidate.count <= 19, let amount = Int64(candidate), amount <= maximum else { break }
            result = candidate
        }
        return result
    }
}

#Preview {
    VStack(spacing: 12) {
        AddEntryFlag(title: "Check the date")
        AddEntryFlag(title: "Already saved", tone: .quiet)
        AddEntryMoreMenu(label: "More") { Button("Discard draft") {} }
    }
    .padding(20)
    .background(PP.Color.paper)
}
