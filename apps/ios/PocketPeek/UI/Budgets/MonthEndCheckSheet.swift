import SwiftUI
import PocketPeekCore

/// 20 Month-end check. A sheet for a past `yyyy-MM` month: "How much did you have?"
/// (`store.endCheck(month:onHand:recordMissing:)`).
struct MonthEndCheckSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let month: String

    @State private var owner: String?
    @State private var checkedLedger = false
    @State private var loadedPreviousCheck = false
    @State private var loading = false
    @State private var saving = false
    @State private var sameCash = true
    @State private var onHand = ""
    @State private var recordMissing = true
    @State private var problem: String?
    @FocusState private var amountFocused: Bool

    init(month: String) {
        self.month = month
    }

    private var plan: MonthPlan? { store.monthPlans.first { $0.month == month } }
    private var spent: Int64 { store.budgetSpent(in: month) }
    private var total: Int64 { plan.map(store.budgetTotal) ?? 0 }
    private var expected: Int64 { max(0, total - spent) }
    private var actual: Int64? { sameCash ? expected : Finance.parseKyat(onHand, allowZero: true) }
    private var gap: Int64 { max(0, expected - (actual ?? expected)) }
    private var ended: Bool { month < Finance.month() }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: PP.Space.cardGap) {
                    if loading {
                        HStack(spacing: PP.Space.m) {
                            ProgressView().tint(PP.Color.forest)
                            Text(store.text("Refreshing entries…", "စာရင်းများ ပြန်ယူနေသည်…")).ppText(.body)
                        }
                        .frame(maxWidth: .infinity, minHeight: 120)
                        .accessibilityElement(children: .combine)
                    } else if checkedLedger, let plan {
                        details(plan)
                    } else {
                        MonoLabel(store.monthTitle(month)).padding(.horizontal, PP.Space.xs)
                    }
                    if !ended, !loading {
                        BudgetNotice(.info, title: store.text("This month has not ended yet. You can check it once it is over.",
                                                              "ဒီလ မကုန်သေးပါ။ လကုန်ပြီးမှ စစ်နိုင်ပါတယ်။"),
                                     systemImage: "calendar")
                    }
                    if let problem {
                        BudgetNotice(.error, title: problem, systemImage: "exclamationmark.triangle")
                            .id("problem")
                            .accessibilityIdentifier("budget.endcheck.error")
                    }
                }
                .padding(.horizontal, PP.Space.screen)
                .padding(.top, PP.Space.s)
                .ppScrollBottomPadding()
            }
            .scrollDismissesKeyboard(.interactively)
            .disabled(saving)
            .onChange(of: amountFocused) { _, focused in
                if focused { withAnimation { proxy.scrollTo("amount", anchor: .center) } }
            }
            .onChange(of: problem) { _, value in
                if value != nil { withAnimation { proxy.scrollTo("problem", anchor: .bottom) } }
            }
        }
        .ppBottomBar {
            if !loading {
                PrimaryButton(checkedLedger ? store.text("Save check", "စစ်ပြီးလက်ကျန် သိမ်းမည်")
                                            : store.text("Refresh and try again", "ပြန်ယူပြီး ထပ်စမ်းမည်"),
                              isLoading: saving) {
                    amountFocused = false
                    if checkedLedger { save() } else { Task { await refresh() } }
                }
                .disabled(saving || (checkedLedger && (plan == nil || actual == nil || !ended)))
                .accessibilityIdentifier(checkedLedger ? "budget.endcheck.save" : "budget.endcheck.refresh")
            }
        }
        .ppSheetNavBar(store.text("Month-end check", "လကုန်စာရင်း စစ်မည်"), cancelTitle: store.text("Cancel", "မလုပ်တော့ပါ"),
                       onCancel: { if !saving { dismiss() } })
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(saving)
        .task {
            owner = store.session?.user.id
            #if DEBUG
            if seedForGallery() { return }
            #endif
            await refresh()
        }
        .onChange(of: store.session?.user.id) { _, next in if next != owner { dismiss() } }
    }

    // MARK: Details

    @ViewBuilder private func details(_ plan: MonthPlan) -> some View {
        let over = spent > total
        VStack(alignment: .leading, spacing: 6) {
            AdaptivePairRow {
                MonoLabel(store.monthTitle(month))
            } trailing: {
                BudgetStatusPill(text: over ? store.text("Over budget", "ဘတ်ဂျက် ကျော်သုံးထား") : store.text("Within budget", "ဘတ်ဂျက်အတွင်း"),
                                 tone: over ? .over : .sun)
            }
            Text(store.text("Expected cash on hand", "မျှော်မှန်းထားသော လက်ကျန်ငွေ")).ppText(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            MoneyText(store.money(expected), variant: .large)
                .accessibilityIdentifier("budget.endcheck.expected")
        }
        .padding(.horizontal, PP.Space.xs)
        .padding(.bottom, PP.Space.xs)

        PPCard {
            BudgetFigureRow(title: store.budgetTitle(month), amount: store.money(total))
            BudgetFigureRow(title: store.text("Spent", "သုံးပြီး"), amount: store.money(spent), role: over ? .clay : .ink)
            BudgetFigureRow(title: store.text("Expected balance", "မျှော်မှန်း လက်ကျန်ငွေ"), amount: store.money(expected),
                            role: .income, strong: true, showsDivider: false)
        }

        if let change = biggestChange(plan) {
            PPCard(verticalPadding: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    MonoLabel(store.text("Biggest change", "အကြီးဆုံး ကွာခြားချက်"))
                    Text(change).ppText(.body, burmese: change.hasMyanmarScript ? true : nil)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }

        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: PP.Space.xxs) {
                Text(store.text("How much did you have?", "လက်ထဲမှာ ဘယ်လောက်ရှိခဲ့သလဲ။")).ppText(.sectionHeading)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(store.text("Include cash, KPay and bank balances.", "လက်ထဲရှိငွေ၊ KPay နဲ့ ဘဏ်လက်ကျန်များကို ထည့်တွက်ပါ။"))
                    .ppText(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, PP.Space.xs)
            VStack(spacing: PP.Space.s) {
                cashChoice(store.text("About ", "ခန့်မှန်း ") + store.money(expected), matches: true)
                cashChoice(store.text("A different amount", "မတူသော ငွေပမာဏ"), matches: false)
            }
            if !sameCash { differentAmount }
        }
        .padding(.top, PP.Space.s)
    }

    private func cashChoice(_ title: String, matches: Bool) -> some View {
        let selected = sameCash == matches
        return Button {
            sameCash = matches
            amountFocused = !matches
        } label: {
            HStack(spacing: PP.Space.m) {
                Text(title).ppText(selected ? .bodyStrong : .body, color: selected ? PP.Color.forest : PP.Color.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ZStack {
                    if selected {
                        Circle().fill(PP.Color.forest)
                        Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                    } else {
                        Circle().strokeBorder(PP.Color.grabber, lineWidth: 1.5)
                    }
                }
                .frame(width: 24, height: 24)
                .accessibilityHidden(true)
            }
            .padding(.horizontal, PP.Space.l)
            .padding(.vertical, PP.Space.s)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(selected ? PP.Color.mintSoft : PP.Color.card,
                        in: RoundedRectangle(cornerRadius: PP.Radius.cardSmall, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: PP.Radius.cardSmall, style: .continuous)
                    .strokeBorder(selected ? PP.Color.forest : PP.Color.line, lineWidth: selected ? 1.5 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private var differentAmount: some View {
        let invalid = !onHand.isEmpty && actual == nil
        PPCard(verticalPadding: 14) {
            VStack(alignment: .leading, spacing: PP.Space.s) {
                MonoLabel(store.text("Actual cash on hand", "လက်ထဲရှိငွေ အမှန်"))
                HStack(alignment: .firstTextBaseline, spacing: PP.Space.s) {
                    TextField("0", text: $onHand)
                        .keyboardType(.numberPad)
                        .focused($amountFocused)
                        .ppText(.sectionHeading, burmese: onHand.hasMyanmarScript ? true : nil)
                        .minimumScaleFactor(0.5)
                        .accessibilityLabel(store.text("Actual balance, Ks", "လက်ရှိ လက်ကျန်ငွေ၊ ကျပ်"))
                        .accessibilityIdentifier("budget.endcheck.amount")
                    Text(store.text("Ks", "ကျပ်")).ppText(.bodyMedium, color: PP.Color.muted)
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 52)
                .background(PP.Color.paper, in: RoundedRectangle(cornerRadius: PP.Radius.input, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: PP.Radius.input, style: .continuous)
                        .strokeBorder(invalid ? PP.Color.clay : amountFocused ? PP.Color.forest : PP.Color.line,
                                      lineWidth: invalid || amountFocused ? 1.5 : 1)
                }
                .contentShape(Rectangle())
                .onTapGesture { amountFocused = true }
            }
        }
        .id("amount")
        if invalid {
            BudgetNotice(.error, title: store.text("Enter a whole-kyat balance of zero or more.", "သုည သို့မဟုတ် သုညထက်များသော ကျပ်ပြည့်ငွေ ဖြည့်ပါ။"),
                         systemImage: "exclamationmark.circle")
        } else if gap > 0 {
            BudgetNotice(.error, title: store.money(gap) + store.text(" less than expected.", " မျှော်မှန်းငွေထက် လျော့နေပါသည်။"),
                         systemImage: "exclamationmark.circle")
            PPCard {
                Toggle(isOn: $recordMissing) {
                    Text(store.text("Record missing spending", "မမှတ်ရသေးသော သုံးငွေကို မှတ်မည်")).ppText(.body)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .toggleStyle(.pp)
                .padding(.vertical, PP.Space.xs)
            }
            Text(recordMissing
                 ? store.text("Adds an Other expense on the last day of the month: ", "လရဲ့နောက်ဆုံးနေ့မှာ Other အသုံးစရိတ်အဖြစ် ထည့်မည့်ငွေ: ") + store.money(gap)
                 : store.text("Save the checked balance without adding an expense.", "အသုံးစရိတ် ထပ်မထည့်ဘဲ စစ်ပြီးသည့်လက်ကျန်ကို သိမ်းမည်။"))
                .ppText(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, PP.Space.xs)
        } else if let actual, actual > expected {
            BudgetNotice(.info, title: store.money(actual - expected) + store.text(" more than expected. This check will save your actual balance.",
                                                                                 " မျှော်မှန်းငွေထက် ပိုနေပါသည်။ အမှန်တကယ်ရှိသည့် လက်ကျန်ကို သိမ်းမည်။"))
        }
    }

    /// The category furthest over its limit and the one furthest under, from the month's real numbers.
    private func biggestChange(_ plan: MonthPlan) -> String? {
        let named = store.categoryAllocations(for: plan).compactMap { allocation -> (String, Int64)? in
            guard case let .named(name) = allocation.category, allocation.limit > 0 else { return nil }
            return (store.categoryTitle(name), allocation.left)
        }
        var parts: [String] = []
        if let over = named.filter({ $0.1 < 0 }).min(by: { $0.1 < $1.1 }) {
            let amount = store.money(over.1 == .min ? .max : -over.1)
            parts.append(store.text("\(over.0) went \(amount) over.", "\(over.0) မှာ \(amount) ကျော်သုံးခဲ့ပါတယ်။"))
        }
        if let under = named.filter({ $0.1 > 0 }).max(by: { $0.1 < $1.1 }) {
            let amount = store.money(under.1)
            parts.append(store.text("\(under.0) came in \(amount) under.", "\(under.0) မှာ \(amount) ပိုကျန်ခဲ့ပါတယ်။"))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    // MARK: Actions

    private func refresh() async {
        guard !loading else { return }
        loading = true; checkedLedger = false; problem = nil
        do {
            try await store.refreshRequired()
            guard owner == store.session?.user.id else { dismiss(); return }
            if plan == nil, !store.canOfferPlanCreation(for: month) {
                try await store.refreshMonthPlan(for: month)
            }
            guard let plan else {
                problem = store.text("No plan was found for this month.", "ဒီလအတွက် အစီအစဉ် မတွေ့ပါ။")
                loading = false
                return
            }
            applyPreviousCheck(plan)
            checkedLedger = true
        } catch { problem = error.localizedDescription }
        loading = false
    }

    private func applyPreviousCheck(_ plan: MonthPlan) {
        if !loadedPreviousCheck, let checked = plan.endCheck.flatMap({ Finance.roundedKyat($0.onHand) }) {
            sameCash = checked == expected
            onHand = store.budgetNumber(checked)
            recordMissing = false
        }
        loadedPreviousCheck = true
    }

    private func save() {
        guard !saving, let actual, checkedLedger, let owner, owner == store.session?.user.id else { return }
        let shouldRecordMissing = !sameCash && recordMissing
        saving = true; problem = nil
        Task {
            guard store.session?.user.id == owner else { return }
            do {
                try await store.endCheck(month: month, onHand: actual, recordMissing: shouldRecordMissing)
                dismiss()
            } catch {
                problem = error.localizedDescription
                saving = false
                checkedLedger = false
            }
        }
    }

    #if DEBUG
    /// The demo ledger cannot refresh from a server, so the gallery opens the checked state directly.
    private func seedForGallery() -> Bool {
        let state = BudgetDebug.state
        guard state.hasPrefix("month-end-"), let plan else { return false }
        applyPreviousCheck(plan)
        checkedLedger = true
        switch state {
        case "month-end-more": sameCash = false; onHand = store.budgetNumber(min(expected, Finance.maxKyat - 250_000) + 250_000)
        case "month-end-less": sameCash = false; onHand = store.budgetNumber(expected / 2)
        case "month-end-zero": sameCash = false; onHand = "0"
        case "month-end-empty": sameCash = false; onHand = ""
        case "month-end-invalid": sameCash = false; onHand = "12.5.0"
        case "month-end-saving": saving = true
        default: break
        }
        return true
    }
    #endif
}
