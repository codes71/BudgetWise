import SwiftUI
import PocketPeekCore

/// Month arithmetic for `yyyy-MM` strings, the same way the services step through months.
enum BudgetMonth {
    static func before(_ month: String) -> String { shifted(month, by: -1) }
    static func after(_ month: String) -> String { shifted(month, by: 1) }

    private static func shifted(_ month: String, by value: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let components = month.split(separator: "-").compactMap { Int($0) }
        guard components.count == 2,
              let start = calendar.date(from: DateComponents(year: components[0], month: components[1], day: 1)),
              let moved = calendar.date(byAdding: .month, value: value, to: start) else { return month }
        let parts = calendar.dateComponents([.year, .month], from: moved)
        return String(format: "%04d-%02d", parts.year ?? 2000, parts.month ?? 1)
    }
}

/// Budget wording shared by the Budgets screens. The Burmese strings are the ones the old screens used.
extension AppStore {
    /// "December" for a `yyyy-MM` month.
    func budgetMonthName(_ month: String) -> String { monthTitle(month, includeYear: false) }

    /// "December budget".
    func budgetTitle(_ month: String) -> String { budgetMonthName(month) + text(" budget", " ဘတ်ဂျက်") }

    /// A grouped number without the "Ks" unit, in the digits the person chose.
    func budgetNumber(_ value: Int64) -> String { MoneyText.split(money(value)).number }

    /// "310,000 of 300,000 Ks".
    func budgetSpentText(_ spent: Int64, of limit: Int64) -> String {
        text(budgetNumber(spent) + " of " + money(limit), money(limit) + " အနက် " + money(spent))
    }

    /// The whole-kyat total of a plan (new money plus carried over).
    func budgetTotal(_ plan: MonthPlan) -> Int64 { Finance.roundedKyat(plan.total) ?? 0 }

    /// What was spent in a `yyyy-MM` month.
    func budgetSpent(in month: String) -> Int64 {
        amount(transactions.filter { $0.date.hasPrefix(month) }, type: .expense)
    }

    func budgetCategoryTitle(_ category: BudgetCategory) -> String {
        switch category {
        case let .named(name): categoryTitle(name)
        case .everythingElse: text("Everything else", "အခြားအသုံးစရိတ်များ")
        }
    }
}

/// An inline message inside a screen: a Clay soft box for a problem, a Mint soft box for a calm note.
struct BudgetNotice: View {
    enum Kind { case error, info }

    private let kind: Kind
    private let title: String?
    private let message: String?
    private let systemImage: String?

    init(_ kind: Kind, title: String? = nil, message: String? = nil, systemImage: String? = nil) {
        self.kind = kind
        self.title = title
        self.message = message
        self.systemImage = systemImage
    }

    private var tint: Color { kind == .error ? PP.Color.clay : PP.Color.forest }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            if let systemImage {
                Image(systemName: systemImage).font(.system(size: 16, weight: .medium)).foregroundStyle(tint)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                if let title {
                    Text(title).ppText(message == nil ? .secondaryStrong : .bodyStrong, color: tint,
                                       burmese: title.hasMyanmarScript ? true : nil)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let message {
                    Text(message).ppText(.secondary, color: tint, burmese: message.hasMyanmarScript ? true : nil)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, PP.Space.l)
        .padding(.vertical, PP.Space.m)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .background(kind == .error ? PP.Color.claySoft : PP.Color.mintSoft,
                    in: RoundedRectangle(cornerRadius: PP.Radius.cardSmall, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// A row with a title block and a trailing value. The value sits beside the title when both fit, and drops
/// below it when the value is very long or the text is very large, so neither is ever pushed off the row.
struct AdaptivePairRow<Leading: View, Trailing: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    private let spacing: CGFloat
    private let leading: Leading
    private let trailing: Trailing

    init(spacing: CGFloat = PP.Space.m, @ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing) {
        self.spacing = spacing
        self.leading = leading()
        self.trailing = trailing()
    }

    var body: some View {
        if typeSize.isAccessibilitySize {
            stacked
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: spacing) {
                    leading.frame(minWidth: 96, idealWidth: 96, maxWidth: .infinity, alignment: .leading)
                    trailing.fixedSize()
                }
                stacked
            }
        }
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: 2) {
            leading
            trailing
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// "10,000 over" or "5,000 left": the number in the money face, the word small beside it. Clay when over.
struct BudgetLeftLabel: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.locale) private var locale
    let left: Int64

    var body: some View {
        let over = left < 0
        let number = store.budgetNumber(over ? (left == .min ? .max : -left) : left)
        let word = store.text(over ? "over" : "left", over ? "ကျော်သုံးထား" : "ကျန်")
        let digits = Text(number)
            .font(PP.Font.font(.rowMoney, burmese: number.hasMyanmarScript, typeSize: typeSize))
            .foregroundStyle(over ? PP.Color.clay : PP.Color.ink)
        let suffix = Text("\u{00A0}" + word)
            .font(PP.Font.font(over ? .secondaryMedium : .secondary, burmese: locale.isBurmese, typeSize: typeSize))
            .foregroundStyle(over ? PP.Color.clay : PP.Color.muted)
        Text("\(digits)\(suffix)")
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .accessibilityLabel(number + " " + store.text("kyat", "ကျပ်") + " " + word)
    }
}

/// A small status pill: "10,000 Ks over budget" on Clay soft, "5,000 Ks left" on Mint soft, a Sun tag.
struct BudgetStatusPill: View {
    enum Tone { case over, calm, sun }

    let text: String
    let tone: Tone

    private var background: Color {
        switch tone {
        case .over: PP.Color.claySoft
        case .calm: PP.Color.mintSoft
        case .sun: PP.Color.sun
        }
    }

    private var foreground: Color {
        switch tone {
        case .over: PP.Color.clay
        case .calm: PP.Color.forest
        case .sun: PP.Color.ink
        }
    }

    var body: some View {
        Text(text)
            .ppText(.secondaryStrong, color: foreground, burmese: text.hasMyanmarScript ? true : nil)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .padding(.horizontal, PP.Space.m)
            .padding(.vertical, PP.Space.xs)
            .frame(minHeight: 28)
            .background(background, in: Capsule())
    }
}

/// The small muted chevron at the end of a row that opens something.
struct BudgetChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(PP.Color.muted)
            .accessibilityHidden(true)
    }
}

#if DEBUG
/// Launch switches for visual checks of states the demo ledger cannot reach on its own.
enum BudgetDebug {
    /// The `-ui-screen` name, so a screen can open in the state the gallery asked for.
    static let state: String = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-ui-screen"), index + 1 < arguments.count else { return "" }
        return arguments[index + 1]
    }()

    /// `-ui-offline` draws the offline notes although the simulator has a network.
    static let offline = ProcessInfo.processInfo.arguments.contains("-ui-offline")
}
#endif

extension AppStore {
    /// Offline, as the Budgets and Settings screens show it.
    var budgetOffline: Bool {
        #if DEBUG
        if BudgetDebug.offline { return true }
        #endif
        return isOffline
    }
}
