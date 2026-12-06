import SwiftUI
import PocketPeekCore

/// 11 to 14 Add entry: hosts the editor, voice, scan and review screens in its own `NavigationStack`.
///
/// The camera and microphone buttons of the editor, and "Type" on the scan screen, swap the first screen
/// in place (`AddEntryActions.switchTo`); each screen keeps its own draft, so nothing typed is lost.
struct AddEntryFlow: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Which screen opens first.
    let mode: AddEntryMode
    /// Empty for a new entry. One row edits that entry in the editor. Every row of a receipt edits the
    /// receipt in the review screen (pass them as `existingReceipt`).
    var editing: [TransactionDTO] = []
    /// Expense or Income for a new manual entry.
    var initialType: TransactionType = .expense
    @State private var current: AddEntryMode?
    @State private var entryType: TransactionType?

    private var destination: AddEntryMode { current ?? mode }
    private var showsChooser: Bool { destination == .chooser && editing.isEmpty }

    var body: some View {
        NavigationStack { root }
            .environment(\.addEntryActions, AddEntryActions(
                close: { dismiss() },
                switchTo: editing.isEmpty ? { current = $0 } : nil))
            // A new account gets fresh screens: drafts and consent belong to one owner.
            .id(store.session?.user.id)
            .presentationDetents(showsChooser && !typeSize.isAccessibilitySize ? [.height(493), .large] : [.large])
            .presentationDragIndicator(showsChooser ? .visible : .hidden)
            .presentationCornerRadius(showsChooser ? 30 : nil)
            .presentationBackground(showsChooser ? PP.Color.card : PP.Color.paper)
    }

    @ViewBuilder private var root: some View {
        if editing.count > 1 {
            receiptEditor
        } else {
            switch destination {
            case .chooser:
                AddEntryChooser(close: { dismiss() }) { next, type in
                    entryType = type
                    current = next
                }
            case .manual: EntryEditorScreen(editing: editing.first, initialType: entryType ?? initialType)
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

private struct AddEntryChooser: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dynamicTypeSize) private var typeSize
    let close: () -> Void
    let choose: (AddEntryMode, TransactionType) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: PP.Space.m) {
                HStack {
                    Text(store.text("Add an entry", "စာရင်းထည့်မည်"))
                        .ppText(.sheetHeading)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: PP.Space.s)
                    Button(action: close) {
                        Image(systemName: "xmark")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(PP.Color.ink)
                            .frame(width: PP.Size.touch, height: PP.Size.touch)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(store.text("Close", "ပိတ်မည်"))
                }
                .padding(.bottom, PP.Space.xs)

                scanOption
                voiceOption

                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: PP.Space.s))
                    : AnyLayout(HStackLayout(spacing: PP.Space.s))
                layout {
                    secondaryOption(store.text("Type it", "ရိုက်ထည့်မည်"), icon: "pencil",
                                    type: .expense, id: "choose-entry-type")
                    secondaryOption(store.text("Add income", "ဝင်ငွေထည့်မည်"), icon: "plus",
                                    type: .income, id: "choose-entry-income")
                }
            }
            .padding(.horizontal, 23)
            .padding(.top, PP.Space.xxl)
            .padding(.bottom, PP.Space.m)
            .frame(maxWidth: 540)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .toolbar(.hidden, for: .navigationBar)
        .background(PP.Color.card.ignoresSafeArea())
    }

    private var scanOption: some View {
        Button { choose(.scan, .expense) } label: {
            VStack(alignment: .leading, spacing: PP.Space.m) {
                HStack {
                    Image(systemName: "viewfinder")
                        .font(.system(size: 24, weight: .medium))
                    Spacer()
                    Image(systemName: "viewfinder")
                        .font(.system(size: 49, weight: .medium))
                }
                .foregroundStyle(PP.Color.forest)
                .accessibilityHidden(true)
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: PP.Space.xs) {
                    Text(store.text("Scan a receipt", "ပြေစာဖတ်မည်"))
                        .ppText(.sheetHeading, color: PP.Color.forest)
                    Text(store.text("Receipts or KPay screenshots", "ပြေစာ သို့မဟုတ် KPay ဖန်သားပြင်ပုံများ"))
                        .ppText(.secondary, color: PP.Color.forest)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(PP.Space.xl)
            .frame(maxWidth: .infinity, minHeight: 174, alignment: .leading)
            .background(PP.Color.sage, in: RoundedRectangle(cornerRadius: 24))
            .contentShape(RoundedRectangle(cornerRadius: 24))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("choose-entry-scan")
    }

    private var voiceOption: some View {
        Button { choose(.voice, .expense) } label: {
            HStack(spacing: PP.Space.m) {
                Image(systemName: "mic")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(PP.Color.forest)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: PP.Space.xxs) {
                    Text(store.text("Say it", "အသံဖြင့်ထည့်မည်"))
                        .ppText(.bodyStrong)
                    Text("မြန်မာလို ပြောထည့်")
                        .ppText(.secondary, color: PP.Color.forest, burmese: true)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(PP.Color.forest)
                    .accessibilityHidden(true)
            }
            .padding(PP.Space.l)
            .frame(minHeight: 77)
            .background(PP.Color.mintSoft, in: RoundedRectangle(cornerRadius: 19))
            .contentShape(RoundedRectangle(cornerRadius: 19))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("choose-entry-voice")
    }

    private func secondaryOption(_ title: String, icon: String, type: TransactionType, id: String) -> some View {
        Button { choose(.manual, type) } label: {
            Label {
                Text(title)
                    .ppText(.bodyMedium)
                    .multilineTextAlignment(.center)
            } icon: {
                Image(systemName: icon).foregroundStyle(PP.Color.forest).accessibilityHidden(true)
            }
            .padding(.horizontal, PP.Space.s)
            .padding(.vertical, PP.Space.xs)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(PP.Color.card, in: RoundedRectangle(cornerRadius: 17))
            .overlay { RoundedRectangle(cornerRadius: 17).strokeBorder(PP.Color.line) }
            .contentShape(RoundedRectangle(cornerRadius: 17))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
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
