import SwiftUI
import PocketPeekCore

/// 09 All entries. Pushed. `month` limits the list to one `yyyy-MM` month; `nil` shows every month.
///
/// The list is a lazy `List` of pre-built rows (day headers and card slices), so a thousand entries scroll
/// smoothly and swipe to delete works. Rows are rebuilt only when the data, the filter or the search changes.
struct AllEntriesScreen: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var router: AppRouter
    var month: String? = nil

    enum Filter: String, CaseIterable { case all, expense, income, receipts }

    private struct DayHeader: Equatable {
        let date: String
        let label: String
        let net: Int64
    }

    private enum Row: Identifiable, Equatable {
        case header(DayHeader)
        case entry(ActivityGroup, CardPosition)

        var id: String {
            switch self {
            case let .header(day): "day-" + day.date
            case let .entry(group, _): group.id
            }
        }
    }

    private struct Content: Equatable {
        var rows: [Row] = []
        var hasAnyEntries = false
    }

    private struct Key: Equatable {
        let revision: Int
        let filter: Filter
        let query: String
        let today: String
        let language: String
        let digits: Bool
    }

    @State private var filter = AllEntriesScreen.launchFilter
    @State private var search = AllEntriesScreen.launchSearch
    @State private var searching = !AllEntriesScreen.launchSearch.isEmpty
    @State private var owner = ""
    @State private var revision = 0
    @State private var cache = HomeCache<Key, Content>()
    @FocusState private var searchFocused: Bool

    var body: some View {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let content = cache.value(for: Key(revision: revision, filter: filter, query: query, today: Finance.date(),
                                           language: store.language, digits: store.myanmarDigits)) { build(query: query) }
        VStack(spacing: 0) {
            if searching { searchField }
            filters
            if content.rows.isEmpty {
                ScrollView { empty(content) }.refreshable { await store.sync() }
            } else {
                list(content)
            }
        }
        .ppPushedNavBar(month.map { store.monthTitle($0) } ?? store.text("All entries", "ငွေစာရင်းအားလုံး")) {
            IconCircleButton(systemImage: searching ? "xmark" : "magnifyingglass",
                             label: searching ? store.text("Clear search", "ရှင်းမည်") : store.text("Search entries", "စာရင်းရှာမည်")) {
                if searching { search = ""; searching = false; searchFocused = false }
                else { searching = true; Task { @MainActor in searchFocused = true } }
            }
            .accessibilityIdentifier("open-search")
        }
        .onReceive(store.$snapshot) { _ in revision &+= 1 }
        .task { if owner.isEmpty { owner = store.session?.user.id ?? "" } }
    }

    // DEBUG launch arguments `-home-filter <all|expense|income|receipts>` and `-home-search <text>` open the list
    // already filtered, so those states can be checked in screenshots without taps.
    private static func launchArgument(_ name: String) -> String? {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
        #else
        return nil
        #endif
    }
    private static var launchFilter: Filter { launchArgument("-home-filter").flatMap(Filter.init(rawValue:)) ?? .all }
    private static var launchSearch: String { launchArgument("-home-search") ?? "" }

    // MARK: Rows

    private func build(query: String) -> Content {
        var rows = HomeMath.ordered(store.transactions)
        if let month { rows = rows.filter { $0.date.hasPrefix(month) } }
        var content = Content(hasAnyEntries: !rows.isEmpty)
        let labels = DayLabeler(store: store)
        var titles: [String: String] = [:]
        func matches(_ row: TransactionDTO) -> Bool {
            switch filter {
            case .all: break
            case .expense: if row.type != .expense { return false }
            case .income: if row.type != .income { return false }
            case .receipts: if row.receiptId == nil { return false }
            }
            guard !query.isEmpty else { return true }
            let title = titles[row.category] ?? store.categoryTitle(row.category)
            titles[row.category] = title
            return [row.description, row.category, title, row.merchant ?? "", row.date]
                .contains { $0.localizedCaseInsensitiveContains(query) }
        }
        // `transactions` is newest first, so days come out in order without sorting again.
        var days: [String] = []
        var byDay: [String: [TransactionDTO]] = [:]
        for row in rows {
            if byDay[row.date] == nil { days.append(row.date) }
            byDay[row.date, default: []].append(row)
        }
        let states = store.homeStates()
        for day in days {
            let groups = HomeMath.groups(byDay[day] ?? [], states: states).filter { $0.rows.contains(where: matches) }
            guard !groups.isEmpty else { continue }
            // The old header rule: income minus spending over the entries shown under this day.
            let shown = groups.flatMap(\.rows)
            let net = HomeMath.amount(shown, type: .income) - HomeMath.amount(shown, type: .expense)
            content.rows.append(.header(DayHeader(date: day, label: labels.header(day), net: net)))
            for (index, group) in groups.enumerated() {
                content.rows.append(.entry(group, .at(index, of: groups.count)))
            }
        }
        return content
    }

    private func list(_ content: Content) -> some View {
        List {
            ForEach(content.rows) { row in
                switch row {
                case let .header(day):
                    dayHeader(day)
                        .listRowInsets(EdgeInsets(top: PP.Space.l, leading: PP.Space.xl, bottom: PP.Space.s, trailing: PP.Space.xl))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                case let .entry(group, position):
                    Button { ActivityRow.open(group, router: router) } label: {
                        ActivityRow(group: group, showsDivider: !position.isLast).homeCardSlice(position)
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 0, leading: PP.Space.screen, bottom: 0, trailing: PP.Space.screen))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            let deleteOwner = owner
                            Task { await store.delete(group.rows, owner: deleteOwner) }
                        } label: {
                            Label(store.text("Delete", "ဖျက်မည်"), systemImage: "trash")
                        }
                        .tint(PP.Color.clay)
                    }
                }
            }
            Color.clear.frame(height: PP.Space.xxl)
                .listRowInsets(EdgeInsets()).listRowBackground(Color.clear).listRowSeparator(.hidden)
                .accessibilityHidden(true)
        }
        .listStyle(.plain)
        .listRowSpacing(0)
        .environment(\.defaultMinListRowHeight, 1)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await store.sync() }
    }

    private func dayHeader(_ day: DayHeader) -> some View {
        // Spending days show the amount plainly; days that end up ahead show a Forest plus.
        let amount = (day.net > 0 ? "+" : "") + store.money(abs(day.net))
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: PP.Space.m) {
                MonoLabel(day.label).fixedSize()
                Spacer(minLength: 0)
                netText(amount, positive: day.net > 0).fixedSize()
            }
            VStack(alignment: .leading, spacing: 2) {
                MonoLabel(day.label)
                netText(amount, positive: day.net > 0).lineLimit(1).minimumScaleFactor(0.6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func netText(_ amount: String, positive: Bool) -> some View {
        Text(amount).ppText(positive ? .secondaryMedium : .secondary, color: positive ? PP.Color.forest : PP.Color.muted,
                            burmese: amount.hasMyanmarScript ? true : nil)
    }

    // MARK: Search and filters

    private var searchField: some View {
        HStack(spacing: PP.Space.s) {
            Image(systemName: "magnifyingglass").font(.system(size: 15, weight: .medium)).foregroundStyle(PP.Color.muted)
                .accessibilityHidden(true)
            TextField(store.text("Search transactions", "ငွေစာရင်းရှာမည်"), text: $search)
                .ppText(.body, burmese: search.hasMyanmarScript ? true : nil)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($searchFocused)
                .accessibilityIdentifier("search-field")
            if !search.isEmpty {
                Button { search = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 17)).foregroundStyle(PP.Color.muted)
                        .frame(width: PP.Size.touch, height: PP.Size.touch).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(store.text("Clear search", "ရှင်းမည်"))
            }
        }
        .padding(.leading, PP.Space.l)
        .padding(.trailing, search.isEmpty ? PP.Space.l : PP.Space.xs)
        .frame(minHeight: 48)
        .background(PP.Color.card, in: Capsule())
        .overlay { Capsule().strokeBorder(PP.Color.line, lineWidth: 1) }
        .padding(.horizontal, PP.Space.screen)
        .padding(.top, PP.Space.s)
    }

    private func title(_ filter: Filter) -> String {
        switch filter {
        case .all: store.text("All", "အားလုံး")
        case .expense: store.text("Expenses", "အသုံးစရိတ်")
        case .income: store.text("Income", "ဝင်ငွေ")
        case .receipts: store.text("Receipts", "ပြေစာများ")
        }
    }

    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: PP.Space.s) {
                ForEach(Filter.allCases, id: \.self) { option in
                    Chip(title(option), isSelected: filter == option) { filter = option }
                        .accessibilityIdentifier("filter-" + option.rawValue)
                }
            }
            .padding(.horizontal, PP.Space.screen)
        }
        .padding(.top, PP.Space.s)
        .padding(.bottom, PP.Space.xs)
        .accessibilityLabel(store.text("Show entries", "စာရင်းရွေးမည်"))
    }

    // MARK: Empty

    @ViewBuilder private func empty(_ content: Content) -> some View {
        Group {
            if !content.hasAnyEntries {
                if let month, !store.transactions.isEmpty {
                    EmptyState(systemImage: "calendar",
                               title: store.text("No entries this month", "ဒီလတွင် စာရင်း မရှိပါ"),
                               message: store.text("Entries dated in \(store.monthTitle(month)) show up here.",
                                                   "\(store.monthTitle(month)) ရက်စွဲပါ စာရင်းများကို ဒီမှာ ပြပါမည်။"))
                } else {
                    EmptyState(systemImage: "list.bullet.rectangle",
                               title: store.text("No activity yet", "ငွေစာရင်း မရှိသေးပါ"),
                               message: store.text("Add an expense or income to get started.", "စတင်ရန် အသုံးစရိတ် သို့မဟုတ် ဝင်ငွေ ထည့်ပါ။"),
                               actionTitle: store.text("Add entry", "စာရင်းထည့်"), action: { router.addEntry(.chooser) })
                }
            } else {
                EmptyState(systemImage: "magnifyingglass",
                           title: store.text("No matching entries", "ကိုက်ညီတဲ့ စာရင်း မရှိပါ"),
                           message: store.text("Try another search or filter.", "အခြားစာလုံးဖြင့် ရှာပါ။"))
            }
        }
        .padding(.top, PP.Space.xxxl)
    }
}
