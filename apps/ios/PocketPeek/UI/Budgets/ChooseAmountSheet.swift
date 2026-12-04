import SwiftUI
import PocketPeekCore

/// The optional parts of `ChooseAmountSheet`. The plan editor fills these in; a plain caller needs none.
struct ChooseAmountOptions {
    /// The small label above the amount ("Spending limit").
    var caption: String?
    /// A muted line under the amount ("Spent in November: 310,000 Ks").
    var detail: String?
    /// One-tap amounts. `nil` derives a few from the starting amount; an empty list shows none.
    var quickPicks: [(title: String, amount: Int64)]?
    /// The title before the suggestion amount. Defaults to "Use recent average: ".
    var suggestionTitle: String?
    /// Amounts above this get a warning but can still be chosen (what is left to allocate in the plan).
    var softLimit: Int64?
    /// The primary button's title. Defaults to "Done".
    var doneTitle: String?
    /// Shows "Remove category" when set.
    var onRemove: (() -> Void)?
    /// Lets the person move the limit to another category: the current name, the choices, the change handler.
    var categoryMenu: (current: String, choices: [String], onChange: (String) -> Void)?
}

/// 18 Choose an amount. A sheet with the keypad that hands back a whole-kyat amount.
struct ChooseAmountSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    /// What the amount is for, shown as the sheet title ("New money", a category name).
    let title: String
    /// The amount to start from; `nil` starts empty.
    let initial: Int64?
    /// An optional one-tap suggestion (for example `store.averageCategorySpending(_:before:)`).
    let suggestion: Int64?
    /// Whether 0 is an accepted answer (carried over may be zero; a category limit may not).
    let allowZero: Bool
    /// The largest amount that can be entered.
    let maximum: Int64
    let options: ChooseAmountOptions
    let onDone: (Int64) -> Void

    @State private var digits: String

    init(title: String, initial: Int64? = nil, suggestion: Int64? = nil, allowZero: Bool = false,
         maximum: Int64 = Finance.maxKyat, options: ChooseAmountOptions = ChooseAmountOptions(),
         onDone: @escaping (Int64) -> Void) {
        self.title = title
        self.initial = initial
        self.suggestion = suggestion
        self.allowZero = allowZero
        self.maximum = min(max(maximum, 0), Finance.maxKyat)
        self.options = options
        self.onDone = onDone
        _digits = State(initialValue: Keypad.digits(for: min(initial ?? 0, min(max(maximum, 0), Finance.maxKyat))))
    }

    private var amount: Int64 { Keypad.amount(digits) ?? 0 }
    private var valid: Bool { amount <= maximum && (allowZero || amount > 0) }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { proxy in
                ScrollView {
                    centre
                        .padding(.horizontal, PP.Space.screen)
                        .padding(.vertical, PP.Space.l)
                        .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            PrimaryButton(options.doneTitle ?? store.text("Done", "ပြီးပါပြီ")) {
                guard valid else { return }
                onDone(amount)
                dismiss()
            }
            .disabled(!valid)
            .padding(.horizontal, PP.Space.screen)
            .padding(.bottom, PP.Space.m)
            .accessibilityIdentifier("budget.amount.done")
            Keypad(digits: $digits, maximum: maximum, myanmarDigits: store.myanmarDigits)
        }
        .ppSheetNavBar(title, cancelTitle: store.text("Cancel", "မလုပ်တော့ပါ"))
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var centre: some View {
        VStack(spacing: PP.Space.xl) {
            VStack(spacing: PP.Space.xxs) {
                if let menu = options.categoryMenu, menu.choices.count > 1 {
                    categoryMenu(menu).padding(.bottom, PP.Space.s)
                }
                if let caption = options.caption { MonoLabel(caption) }
                MoneyText(store.money(amount), variant: .hero)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("budget.amount")
                if let detail = options.detail {
                    Text(detail).ppText(.secondary).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 6)
                }
            }
            hint
            let picks = quickPicks
            if !picks.isEmpty { pickChips(picks) }
            VStack(spacing: 0) {
                if let suggestion, suggestion > 0, suggestion <= maximum {
                    TextButton((options.suggestionTitle ?? store.text("Use recent average: ", "လတ်တလော ပျမ်းမျှငွေ သုံးမည်: ")) + store.money(suggestion)) {
                        digits = Keypad.digits(for: suggestion)
                    }
                }
                if options.onRemove != nil {
                    DestructiveButton(store.text("Remove category", "ကဏ္ဍ ဖယ်ရှားမည်")) {
                        options.onRemove?()
                        dismiss()
                    }
                }
            }
        }
    }

    @ViewBuilder private var hint: some View {
        if let soft = options.softLimit, amount > max(soft, 0) {
            BudgetNotice(.error, title: store.money(amount - max(soft, 0)) + store.text(" more than is left to allocate.", " ခွဲဝေနိုင်သည့်ငွေထက် ပိုနေပါသည်။"),
                         systemImage: "exclamationmark.circle")
        } else if !allowZero, amount == 0 {
            Text(store.text("Enter a whole-kyat amount greater than zero.", "သုညထက်များသော ကျပ်ပြည့်ငွေကို ဖြည့်ပါ။"))
                .ppText(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The caller's quick picks, or a few round amounts around the starting amount.
    private var quickPicks: [(title: String, amount: Int64)] {
        if let given = options.quickPicks { return given.filter { $0.amount > 0 && $0.amount <= maximum } }
        let base = [initial, suggestion].compactMap { $0 }.first { $0 > 0 }
        var amounts: [Int64]
        if let base {
            let step = Self.step(for: base)
            let rounded = max(step, base / step * step)
            amounts = [rounded - step, rounded, rounded.addingReportingOverflow(step).partialValue,
                       rounded.addingReportingOverflow(2 * step).partialValue]
            if rounded != base { amounts.append(base) }
        } else {
            amounts = [50_000, 100_000, 150_000, 200_000]
        }
        var seen = Set<Int64>()
        return amounts.filter { $0 > 0 && $0 <= maximum && seen.insert($0).inserted }.sorted().prefix(4)
            .map { (store.budgetNumber($0), $0) }
    }

    /// A round step near a sixth of the amount: 1, 2 or 5 times a power of ten, at least 1,000.
    private static func step(for amount: Int64) -> Int64 {
        let target = max(amount / 6, 1_000)
        var power: Int64 = 1_000
        while power <= target / 10 { power *= 10 }
        for factor: Int64 in [1, 2, 5] where power * factor >= target { return power * factor }
        return power * 10
    }

    @ViewBuilder private func pickChips(_ picks: [(title: String, amount: Int64)]) -> some View {
        let chips = ForEach(picks, id: \.amount) { pick in
            Chip(pick.title, isSelected: amount == pick.amount) { digits = Keypad.digits(for: pick.amount) }
                .accessibilityLabel(store.money(pick.amount))
        }
        if typeSize.isAccessibilitySize {
            ChipFlow(spacing: 6) { chips }
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { chips }
                ChipFlow(spacing: 6) { chips }
            }
        }
    }

    private func categoryMenu(_ menu: (current: String, choices: [String], onChange: (String) -> Void)) -> some View {
        Menu {
            ForEach(menu.choices, id: \.self) { name in
                Button {
                    menu.onChange(name)
                } label: {
                    if name == menu.current {
                        Label(store.categoryTitle(name), systemImage: "checkmark")
                    } else {
                        Text(store.categoryTitle(name))
                    }
                }
            }
        } label: {
            let name = store.categoryTitle(menu.current)
            HStack(spacing: 6) {
                Text(name).ppText(.secondaryMedium, color: PP.Color.forest, burmese: name.hasMyanmarScript ? true : nil)
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(PP.Color.forest)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: PP.Size.chip)
            .background(PP.Color.card, in: Capsule())
            .overlay { Capsule().strokeBorder(PP.Color.line, lineWidth: 1) }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(store.text("Category", "ကဏ္ဍ") + ", " + store.categoryTitle(menu.current))
    }
}
