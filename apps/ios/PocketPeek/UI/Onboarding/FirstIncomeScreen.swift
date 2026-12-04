import SwiftUI
import UIKit
import PocketPeekCore

/// 05 First income: one amount, one source, saved as a single income entry dated today.
struct FirstIncomeScreen: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Binding var income: StartingIncome
    /// The account the flow started with. Saving stops if the session changed underneath.
    let owner: String
    @State private var saving = false
    @State private var saved = false
    @State private var problem: String?

    private static let quickAmounts: [Int64] = [500_000, 800_000, 1_250_000, 2_000_000]
    private static let sources = ["Salary", "Shop", "Family", "Other"]

    private var amount: Int64? { Keypad.amount(income.amount) }
    private var canSave: Bool { !saving && !saved && !owner.isEmpty && amount != nil }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Text(store.text("What comes in each month?", "တစ်လကို ဝင်ငွေ ဘယ်လောက်ရလဲ။"))
                    .ppText(.largeTitle)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, PP.Space.screenText)
                    .padding(.top, PP.Space.s)
                    .padding(.bottom, 4)
                figure
                quickAmounts
                sourceCard.padding(.horizontal, PP.Space.screen)
                Text(store.text("A rough number is fine. It is saved as an income entry dated today.",
                                "အကြမ်းဖျင်း ပမာဏဆိုလည်း ရပါတယ်။ ဤစာရင်းကို ယနေ့ရက်စွဲဖြင့် သိမ်းပါမည်။"))
                    .ppText(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, PP.Space.screenText)
                    .padding(.top, 10)
                if let problem {
                    Text(problem)
                        .ppText(.secondary, color: PP.Color.clay, burmese: problem.hasMyanmarScript ? true : nil)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, PP.Space.screenText)
                        .padding(.top, PP.Space.s)
                        .accessibilityIdentifier("income-problem")
                }
            }
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .padding(.bottom, PP.Space.s)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                PrimaryButton(store.text("Start budgeting", "ဘတ်ဂျက် စတင်မည်"), isLoading: saving, action: save)
                    .disabled(!canSave)
                    .accessibilityIdentifier("income-save")
                    .padding(.horizontal, PP.Space.screen)
                    .padding(.top, 14)
                    .padding(.bottom, PP.Space.m)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                    .background(PP.Color.paper)
                Keypad(digits: $income.amount, myanmarDigits: store.myanmarDigits)
                    .disabled(saving || saved)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) { navBar }
        .ppScreenBackground()
        .onChange(of: income.amount) { problem = nil }
        .onChange(of: problem) { _, message in
            if let message { AccessibilityNotification.Announcement(message).post() }
        }
        #if DEBUG
        .onAppear(perform: applyDebugFixture)
        #endif
    }

    // MARK: Parts

    private var navBar: some View {
        ZStack {
            AuthStepIndicator(step: 2, total: 2)
            HStack(spacing: PP.Space.s) {
                IconCircleButton(.back, label: store.text("Back", "နောက်သို့")) { dismiss() }
                Spacer(minLength: PP.Space.s)
                TextButton(store.text("Skip", "ကျော်မည်")) { finish(with: nil) }
                    .padding(.trailing, 4)
                    .accessibilityIdentifier("income-skip")
            }
            // Leaving while the entry is being written would hide whether it was saved.
            .disabled(saving)
        }
        .padding(.horizontal, PP.Space.screen)
        .padding(.top, 4)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, minHeight: PP.Size.navBar)
        .background(PP.Color.paper)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private var figure: some View {
        let label = store.text("Income amount in kyat", "ဝင်ငွေ ပမာဏ ကျပ်")
        let formatted = store.money(amount ?? 0)
        return VStack(spacing: 2) {
            MonoLabel(store.text("Income · kyat", "ဝင်ငွေ ပမာဏ · ကျပ်")).accessibilityHidden(true)
            MoneyText(formatted, variant: .hero, role: .income, plus: false,
                      spokenLabel: "\(label), \(MoneyText.split(formatted).number)")
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .contextMenu {
                    Button { paste(UIPasteboard.general.string) } label: {
                        Label(store.text("Paste", "ကူးထည့်မည်"), systemImage: "doc.on.clipboard")
                    }
                    if amount != nil {
                        Button { UIPasteboard.general.string = income.amount } label: {
                            Label(store.text("Copy", "ကူးယူမည်"), systemImage: "doc.on.doc")
                        }
                    }
                }
                .accessibilityAction(named: Text(store.text("Paste", "ကူးထည့်မည်"))) { paste(UIPasteboard.general.string) }
                .accessibilityIdentifier("income-amount")
        }
        .padding(.horizontal, PP.Space.screen)
        .padding(.top, PP.Space.s)
        .padding(.bottom, 14)
        .disabled(saving || saved)
    }

    private var quickAmounts: some View {
        // One even row when it fits, wrapping lines when the text is large or the screen narrow.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { ForEach(Self.quickAmounts, id: \.self) { quickChip($0, fills: true) } }
            ChipFlow(spacing: 6) { ForEach(Self.quickAmounts, id: \.self) { quickChip($0, fills: false) } }
        }
        .padding(.horizontal, PP.Space.screen)
        .padding(.bottom, 10)
        .disabled(saving || saved)
    }

    private func quickChip(_ value: Int64, fills: Bool) -> some View {
        let selected = amount == value
        let number = MoneyText.split(store.money(value)).number
        return Button { income.amount = Keypad.digits(for: value) } label: {
            Text(number)
                .ppText(selected ? .secondaryStrong : .secondary, color: selected ? PP.Color.forest : PP.Color.ink,
                        burmese: number.hasMyanmarScript ? true : nil)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, fills ? 6 : 14)
                .frame(maxWidth: fills ? .infinity : nil, minHeight: PP.Size.chip)
                .background(selected ? PP.Color.mint : .clear, in: Capsule())
                .overlay { if !selected { Capsule().strokeBorder(PP.Color.line, lineWidth: 1) } }
                // 36pt drawn, 44pt tappable.
                .padding(.vertical, 4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(store.text("\(number) kyat", "\(number) ကျပ်"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var sourceCard: some View {
        PPCard(verticalPadding: 10) {
            MonoLabel(store.text("From", "ရင်းမြစ်")).padding(.top, 4).accessibilityAddTraits(.isHeader)
            ChipFlow {
                ForEach(Self.sources, id: \.self) { source in
                    Chip(localized(source), isSelected: income.source == source) { income.source = source }
                }
            }
            .padding(.top, 6)
        }
        .disabled(saving || saved)
    }

    private func localized(_ source: String) -> String {
        switch source {
        case "Salary": return store.text("Salary", "လစာ")
        case "Shop": return store.text("Shop", "ဆိုင်")
        case "Family": return store.text("Family", "မိသားစု")
        default: return store.text("Other", "အခြား")
        }
    }

    // MARK: Actions

    /// Accepts what `Finance.parseKyat` accepts: grouped digits, Myanmar digits, "Ks", "ကျပ်", lakh.
    private func paste(_ text: String?) {
        guard !saving, !saved else { return }
        guard let text, let value = Finance.parseKyat(text) else {
            problem = store.text("That is not a kyat amount. Use whole kyat above zero.",
                                 "ဒါက ကျပ်ပမာဏ မဟုတ်ပါ။ သုညထက်ကြီးတဲ့ ကျပ်အပြည့် ထည့်ပါ။")
            return
        }
        income.amount = Keypad.digits(for: value)
        problem = nil
    }

    private func save() {
        guard canSave else { return }
        finish(with: income)
    }

    private func finish(with entry: StartingIncome?) {
        guard !saving, !saved, owner == store.session?.user.id else { return }
        saving = true
        problem = nil
        Task {
            defer { saving = false }
            do {
                if let entry { try await entry.save(owner: owner, store: store) }
                try await store.finishOnboarding(owner: owner)
                saved = true
            } catch { problem = error.localizedDescription }
        }
    }

    #if DEBUG
    /// `-income-digits <n>` and `-income-paste <text>`: amounts for visual checks that cannot be typed without taps.
    private func applyDebugFixture() {
        let arguments = ProcessInfo.processInfo.arguments
        guard store.isDesignLab else { return }
        if let index = arguments.firstIndex(of: "-income-digits"), index + 1 < arguments.count {
            income.amount = Keypad.normalized(arguments[index + 1])
        }
        if let index = arguments.firstIndex(of: "-income-paste"), index + 1 < arguments.count {
            paste(arguments[index + 1])
        }
    }
    #endif
}

#Preview {
    NavigationStack {
        FirstIncomeScreen(income: .constant(StartingIncome(amount: "1250000")), owner: "preview")
    }
}
