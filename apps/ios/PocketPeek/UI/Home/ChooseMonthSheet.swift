import SwiftUI
import PocketPeekCore

/// 07 Choose month. A sheet that writes the chosen `yyyy-MM` month into `selection` and dismisses.
///
/// Only months that make sense can be picked: months with entries, months with a plan, this month and the
/// month already shown (the old screen's rule).
struct ChooseMonthSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var selection: String
    @State private var picked: String?
    @State private var year: Int?
    @State private var revision = 0
    @State private var cache = HomeCache<Key, Months>()

    private struct Key: Equatable {
        let revision: Int
        let selection: String
        let current: String
    }

    private struct Totals {
        var spent: Int64 = 0
        var income: Int64 = 0
        var entries = 0
    }

    private struct Months {
        var totals: [String: Totals] = [:]
        var selectable: Set<String> = []
        var years: ClosedRange<Int> = 2000...2000
    }

    private func build() -> Months {
        var months = Months()
        var rows: [String: [TransactionDTO]] = [:]
        for row in store.transactions { rows[String(row.date.prefix(7)), default: []].append(row) }
        for (month, list) in rows {
            months.totals[month] = Totals(spent: HomeMath.amount(list, type: .expense), income: HomeMath.amount(list, type: .income), entries: list.count)
        }
        months.selectable = Set(rows.keys).union(store.monthPlans.map(\.month)).union([Finance.month(), selection])
            .filter(Finance.validMonth)
        let years = months.selectable.map(HomeMath.year(of:))
        months.years = (years.min() ?? 2000)...(years.max() ?? 2000)
        return months
    }

    var body: some View {
        let months = cache.value(for: Key(revision: revision, selection: selection, current: Finance.month()), build: build)
        let chosen = picked ?? selection
        let shownYear = min(max(year ?? HomeMath.year(of: chosen), months.years.lowerBound), months.years.upperBound)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                yearStepper(shownYear, range: months.years)
                grid(shownYear, months: months, chosen: chosen)
                HStack(spacing: PP.Space.s) {
                    Circle().fill(PP.Color.sage).frame(width: 4, height: 4).accessibilityHidden(true)
                    Text(store.text("Months with entries", "စာရင်းရှိသော လများ")).ppText(.secondary)
                }
                .padding(.horizontal, PP.Space.screenText)
                .padding(.top, PP.Space.m)
                summary(chosen, totals: months.totals[chosen] ?? Totals())
            }
            .ppScrollBottomPadding()
        }
        .ppSheetNavBar(store.text("Choose month", "လ ရွေးပါ"), cancelTitle: store.text("Cancel", "မလုပ်တော့ပါ"), showsGrabber: true)
        .ppBottomBar {
            PrimaryButton(store.text("Show \(store.monthTitle(chosen, includeYear: false))",
                                     "\(store.monthTitle(chosen, includeYear: false)) ကို ပြမည်")) {
                selection = chosen
                dismiss()
            }
            .accessibilityIdentifier("show-month")
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.hidden)
        .onReceive(store.$snapshot) { _ in revision &+= 1 }
    }

    private func yearStepper(_ shown: Int, range: ClosedRange<Int>) -> some View {
        HStack {
            IconCircleButton(.back, label: store.text("Previous year", "ယခင်နှစ်")) { year = shown - 1 }
                .disabled(shown <= range.lowerBound)
                .opacity(shown <= range.lowerBound ? 0.4 : 1)
            Spacer()
            Text(shown.formatted(.number.grouping(.never).locale(store.displayLocale)))
                .ppText(.sectionHeading)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            IconCircleButton(systemImage: "chevron.right", label: store.text("Next year", "နောက်နှစ်")) { year = shown + 1 }
                .disabled(shown >= range.upperBound)
                .opacity(shown >= range.upperBound ? 0.4 : 1)
        }
        .padding(.horizontal, PP.Space.screen)
        .padding(.top, PP.Space.m)
        .padding(.bottom, PP.Space.l)
    }

    private func grid(_ shown: Int, months: Months, chosen: String) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: PP.Space.s), count: typeSize.isAccessibilitySize ? 2 : 3)
        return LazyVGrid(columns: columns, spacing: PP.Space.s) {
            ForEach(1...12, id: \.self) { number in
                let month = String(format: "%04d-%02d", shown, number)
                monthPill(month, selectable: months.selectable.contains(month),
                          hasEntries: (months.totals[month]?.entries ?? 0) > 0, selected: month == chosen)
            }
        }
        .padding(.horizontal, PP.Space.screen)
    }

    private func shortName(_ month: String) -> String {
        guard let date = HomeMath.firstDay(of: month) else { return month }
        let formatter = DateFormatter()
        formatter.calendar = HomeMath.calendar; formatter.timeZone = HomeMath.calendar.timeZone
        formatter.locale = store.displayLocale
        formatter.setLocalizedDateFormatFromTemplate("LLL")
        return formatter.string(from: date)
    }

    private func monthPill(_ month: String, selectable: Bool, hasEntries: Bool, selected: Bool) -> some View {
        Button { picked = month } label: {
            VStack(spacing: 2) {
                Text(shortName(month))
                    .ppText(selected ? .bodyStrong : .body, color: selected ? .white : selectable ? PP.Color.ink : PP.Color.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Circle().fill(hasEntries ? (selected ? PP.Color.mint : PP.Color.sage) : .clear).frame(width: 4, height: 4)
            }
            .padding(.top, 4)
            .padding(.bottom, typeSize.isAccessibilitySize ? 6 : 0)
            .padding(.horizontal, PP.Space.s)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(selected ? PP.Color.forest : selectable ? PP.Color.card : .clear, in: Capsule())
            .overlay { Capsule().strokeBorder(selected ? PP.Color.forest : PP.Color.line, lineWidth: 1) }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!selectable)
        .accessibilityLabel(store.monthTitle(month))
        .accessibilityValue(hasEntries ? store.text("Has entries", "စာရင်းရှိသည်") : "")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func summary(_ month: String, totals: Totals) -> some View {
        VStack(alignment: .leading, spacing: PP.Space.s) {
            MonoLabel(store.monthTitle(month)).padding(.horizontal, PP.Space.xs)
            PPCard {
                HomeValueRow { MonoLabel(store.text("Spent", "သုံးငွေ")) } value: { MoneyText(store.money(totals.spent)) }
                HomeValueRow { MonoLabel(store.text("Income", "ဝင်ငွေ")) } value: {
                    MoneyText(store.money(totals.income), role: totals.income > 0 ? .income : .ink)
                }
                HomeValueRow(showsDivider: false) { MonoLabel(store.text("Entries", "စာရင်း")) } value: {
                    Text(store.count(totals.entries)).ppText(.rowMoney, burmese: store.myanmarDigits ? true : nil)
                }
            }
        }
        .padding(.horizontal, PP.Space.screen)
        .padding(.top, PP.Space.xxl)
    }
}
