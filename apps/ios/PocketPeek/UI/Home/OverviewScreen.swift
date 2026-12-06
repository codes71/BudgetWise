import SwiftUI
import PocketPeekCore

/// 06 Overview. The Home tab's top-level screen: it shows `router.homeMonth`.
///
/// What is left comes from `AppStore.ledgerBalance(in:)`: a confirmed carry-over plus income, minus spending.
/// While the carry-over is not confirmed the figure is labelled as net activity, never as money left.
struct OverviewScreen: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var revision = 0
    @State private var cache = HomeCache<Key, MonthSummary>()

    private struct Key: Equatable {
        let month: String
        let revision: Int
        let today: String
        let demo: Bool
    }

    var body: some View {
        let month = router.homeMonth
        let summary = cache.value(for: Key(month: month, revision: revision, today: Finance.date(), demo: store.isDemo)) {
            store.monthSummary(for: month)
        }
        VStack(spacing: 0) {
            header(month)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if store.failedCount > 0, store.notice == nil {
                        Banner(.notice, message: store.text("Some entries need attention. Open Settings to retry sync.",
                                                           "ချိတ်ဆက်ရန် ဆက်တင်ထဲတွင် ပြန်စမ်းပါ။"),
                               actionTitle: store.text("Settings", "ဆက်တင်"), action: { router.push(.settings) })
                            .padding(.horizontal, PP.Space.screen)
                            .padding(.top, PP.Space.s)
                    }
                    hero(summary)
                    tiles(summary)
                    if summary.plan == nil, summary.period != .past, store.canOfferPlanCreation(for: month) {
                        planPrompt(month)
                    }
                    recent(summary)
                }
                .ppScrollBottomPadding()
            }
            .refreshable { await store.sync() }
        }
        .ppScreenBackground()
        .onReceive(store.$snapshot) { _ in revision &+= 1 }
        .task(id: month + (store.isOffline ? "-offline" : "-online")) { await store.refreshLedgerCarry(for: month) }
    }

    // MARK: Header

    private func header(_ month: String) -> some View {
        HStack(spacing: PP.Space.s) {
            Button { router.present(.chooseMonth(.home)) } label: {
                HStack(spacing: 6) {
                    MonoLabel(store.monthTitle(month)).lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(PP.Color.muted)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: PP.Size.touch)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(store.monthTitle(month))
            .accessibilityHint(store.text("Choose month", "လ ရွေးပါ"))
            .accessibilityIdentifier("statement-month")
            Spacer(minLength: PP.Space.s)
            Button { Task { await store.sync() } } label: {
                Text(store.syncStatusText)
                    .ppText(.secondary)
                    .lineLimit(1)
                    .frame(minWidth: PP.Size.touch, minHeight: PP.Size.touch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(store.syncing || store.isDemo)
            .accessibilityHint(store.text("Sync now", "ယခု ချိတ်ဆက်မည်"))
            IconCircleButton(.gear, label: store.text("Settings", "ဆက်တင်")) { router.push(.settings) }
                .accessibilityIdentifier("open-settings")
        }
        .padding(.horizontal, PP.Space.screenText)
        .frame(minHeight: PP.Size.touch)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    // MARK: Hero

    private func heroLabel(_ summary: MonthSummary) -> String {
        let thisMonth = summary.period == .current
        if !summary.carryConfirmed { return store.text("Net activity", "အသားတင်ငွေ") }
        if summary.overspent {
            return thisMonth ? store.text("Overspent this month", "ဒီလ ပိုသုံးငွေ") : store.text("Overspent", "ပိုသုံးငွေ")
        }
        return thisMonth ? store.text("Left this month", "ဒီလ ကျန်ငွေ") : store.text("Left", "လက်ကျန်ငွေ")
    }

    private func basisText(_ summary: MonthSummary) -> String {
        if summary.available <= 0 {
            return summary.carryConfirmed ? store.text("No income yet", "ဝင်ငွေ မရှိသေးပါ") : store.text("No income recorded", "ဝင်ငွေ မှတ်မထားပါ")
        }
        let amount = store.money(summary.available)
        if let carry = summary.carry, carry > 0 { return store.text("of \(amount) available", "ရနိုင်ငွေ \(amount) ထဲမှ") }
        return store.text("of \(amount) income", "ဝင်ငွေ \(amount) ထဲမှ")
    }

    private func spentText(_ summary: MonthSummary) -> String {
        guard let ratio = summary.spentRatio else {
            return summary.spent > 0 ? store.text("\(store.money(summary.spent)) spent", "\(store.money(summary.spent)) သုံးပြီး")
                                     : store.text("Nothing spent", "မသုံးရသေးပါ")
        }
        return store.text("\(store.percent(ratio)) spent", "\(store.percent(ratio)) သုံးပြီး")
    }

    private func hero(_ summary: MonthSummary) -> some View {
        let label = heroLabel(summary)
        // Overspent with a confirmed carry-over: the label says "overspent", so the figure carries no minus sign.
        let figure = store.money(summary.carryConfirmed ? abs(summary.left) : summary.left)
        let basis = basisText(summary)
        let spent = spentText(summary)
        let over = summary.overspent
        // No negative progress: an overspent month is a full Clay bar, and no income with spending is one too.
        let progress = summary.spentRatio ?? (summary.spent > 0 ? 1 : 0)
        return Button { router.push(.balanceBreakdown(month: summary.month)) } label: {
            VStack(alignment: .leading, spacing: 0) {
                MonoLabel(label, color: over ? PP.Color.clay : PP.Color.muted)
                MoneyText(figure, variant: .hero, role: over ? .clay : .ink)
                if !summary.carryConfirmed {
                    Text(store.text("Carried over is not confirmed yet. Showing income minus spending.",
                                    "သယ်လာငွေကို အတည်မပြုရသေးပါ။ ဝင်ငွေထဲမှ သုံးငွေနုတ်ထားသော ပမာဏကို ပြထားပါသည်။"))
                        .ppText(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, PP.Space.xs)
                } else if over {
                    Text(store.text("Spending is above your balance", "အသုံးစရိတ်သည် လက်ကျန်ထက် များနေသည်"))
                        .ppText(.secondary, color: PP.Color.clay)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, PP.Space.xs)
                }
                VStack(alignment: .leading, spacing: 10) {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: PP.Space.m) {
                            Text(basis).ppText(.secondary).lineLimit(1)
                            Spacer(minLength: 0)
                            Text(spent).ppText(.secondary, color: over ? PP.Color.clay : nil).lineLimit(1)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(basis).ppText(.secondary).fixedSize(horizontal: false, vertical: true)
                            Text(spent).ppText(.secondary, color: over ? PP.Color.clay : nil).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    ProgressBar(value: progress, over: over || (summary.spentRatio == nil && summary.spent > 0))
                        .accessibilityHidden(true)
                }
                .padding(.top, PP.Space.m)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(label)
        .accessibilityValue([spoken(figure), basis, spent].joined(separator: ", "))
        .accessibilityHint(store.text("Show breakdown", "အသေးစိတ် ကြည့်ရန်"))
        .accessibilityIdentifier("remaining-balance")
        .padding(.horizontal, PP.Space.screenText)
        .padding(.top, PP.Space.xxl)
        .padding(.bottom, 28)
    }

    private func spoken(_ money: String) -> String {
        let parts = MoneyText.split(money)
        return parts.unit.isEmpty ? money : parts.number + " " + store.text("kyat", "ကျပ်")
    }

    // MARK: Stat tiles

    @ViewBuilder private func tiles(_ summary: MonthSummary) -> some View {
        let spent = store.money(summary.spent)
        let past = summary.period == .past
        let dailyAmount = past ? summary.perDaySpent : summary.perDayLeft
        let perDay = dailyAmount.map(store.money)
        let perDayLabel = past ? store.text("Per day spent", "တစ်ရက်လျှင် သုံးငွေ") : store.text("Per day left", "တစ်ရက်လျှင် ကျန်ငွေ")
        // Side by side only while both figures can stay readable in half the width.
        let stacked = typeSize.isAccessibilitySize || max(spent.count, perDay?.count ?? 0) > 15
        let layout = stacked ? AnyLayout(VStackLayout(spacing: PP.Space.cardGap)) : AnyLayout(HStackLayout(alignment: .top, spacing: PP.Space.cardGap))
        layout {
            tile(store.text("Spent", "သုံးငွေ"), value: spent)
            tile(perDayLabel, value: perDay)
        }
        .padding(.horizontal, PP.Space.screen)
    }

    private func tile(_ label: String, value: String?) -> some View {
        PPCard(radius: PP.Radius.cardSmall, verticalPadding: 14) {
            MonoLabel(label).lineLimit(2)
            Group {
                if let value {
                    MoneyText(value)
                } else {
                    Text(store.text("Not confirmed yet", "အတည်မပြုရသေးပါ")).ppText(.secondary)
                }
            }
            .padding(.top, PP.Space.xs)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: No plan yet

    private func planPrompt(_ month: String) -> some View {
        let name = store.monthTitle(month, includeYear: false)
        return PPCard(verticalPadding: 14) {
            HStack(alignment: .top, spacing: PP.Space.m) {
                CategoryIconTile(systemImage: "chart.pie")
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.text("No plan for \(name) yet", "\(name)အတွက် အစီအစဉ် မရှိသေးပါ"))
                        .ppText(.bodyStrong).fixedSize(horizontal: false, vertical: true)
                    Text(store.text("Set your money for the month and split it by category.",
                                    "ဒီလအတွက် ငွေကို သတ်မှတ်ပြီး အမျိုးအစားအလိုက် ခွဲပါ။"))
                        .ppText(.secondary).fixedSize(horizontal: false, vertical: true)
                    TextButton(store.text("Set a plan", "အစီအစဉ် ဖန်တီးမည်")) {
                        router.present(.planEditor(month: month, startingCategory: nil))
                    }
                    .accessibilityIdentifier("set-plan")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, PP.Space.screen)
        .padding(.top, PP.Space.cardGap)
    }

    // MARK: Recent

    @ViewBuilder private func recent(_ summary: MonthSummary) -> some View {
        if summary.recent.isEmpty {
            Group {
                if !summary.hasAnyEntries {
                    EmptyState(systemImage: "wallet.bifold",
                               title: store.text("Add your first expense", "ပထမဆုံး အသုံးစရိတ် ထည့်ပါ"),
                               message: store.text("Your spending and balance will appear here.", "သုံးငွေနှင့် လက်ကျန်ကို ဒီမှာ ကြည့်နိုင်ပါတယ်။"),
                               actionTitle: store.text("Add entry", "စာရင်းထည့်"), action: { router.addEntry(.chooser) })
                } else {
                    EmptyState(systemImage: "calendar",
                               title: summary.period == .current
                                   ? store.text("No entries this month", "ဒီလတွင် စာရင်း မရှိပါ")
                                   : store.text("No entries in \(store.monthTitle(summary.month, includeYear: false))",
                                                "\(store.monthTitle(summary.month, includeYear: false))တွင် စာရင်း မရှိပါ"),
                               message: store.text("Entries dated in \(store.monthTitle(summary.month)) show up here.",
                                                   "\(store.monthTitle(summary.month)) ရက်စွဲပါ စာရင်းများကို ဒီမှာ ပြပါမည်။"),
                               actionTitle: store.text("All entries", "ငွေစာရင်းအားလုံး"), action: { router.push(.allEntries(month: nil)) })
                }
            }
            .padding(.top, PP.Space.xl)
        } else {
            let labels = DayLabeler(store: store)
            HStack(alignment: .center, spacing: PP.Space.m) {
                Text(store.text("Recent", "လတ်တလော")).ppText(.sectionHeading).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                TextButton(store.text("See all", "အားလုံးကြည့်မည်")) {
                    router.push(.allEntries(month: summary.period == .current ? nil : summary.month))
                }
                .accessibilityIdentifier("open-all-entries")
            }
            .padding(.horizontal, PP.Space.screenText)
            .padding(.top, PP.Space.xl)
            .padding(.bottom, PP.Space.xs)
            PPCard {
                ForEach(Array(summary.recent.enumerated()), id: \.element.id) { index, group in
                    Button { ActivityRow.open(group, router: router) } label: {
                        ActivityRow(group: group, day: labels.short(group.date), showsDivider: index < summary.recent.count - 1)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, PP.Space.screen)
        }
    }
}

#Preview { StubScreen(name: "Home") }
