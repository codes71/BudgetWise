import SwiftUI
import PocketPeekCore

/// The two top-level tabs of the floating bar.
enum AppTab: Hashable {
    case home, budgets
}

/// A screen pushed onto the current tab's `NavigationStack`. Push with `router.push(_:)`.
enum AppRoute: Hashable {
    /// 21 Settings. Opened from the gear button on Overview and Budgets.
    case settings
    /// 22 Delete account. Pushed from Settings.
    case deleteAccount
    /// 08 Balance breakdown for a `yyyy-MM` month.
    case balanceBreakdown(month: String)
    /// 09 All entries. `month` limits the list to one `yyyy-MM` month; `nil` shows every month.
    case allEntries(month: String?)
    /// 10 Receipt detail for the entries that share this `receiptId`.
    case receipt(id: String)
    /// 16 Category entries: one plan category (or "everything else") in a `yyyy-MM` month.
    case categoryEntries(month: String, category: BudgetCategory)
}

/// How the Add entry sheet opens.
enum AddEntryMode: String, Hashable {
    /// A choice of scan, voice, manual expense, or income.
    case chooser
    /// 11 Entry editor with the keypad.
    case manual
    /// 12 Voice entry.
    case voice
    /// 13 Scan receipt.
    case scan
}

/// A sheet presented over the main shell. Present with `router.present(_:)`.
enum AppSheet: Identifiable {
    /// 11 to 14 Add entry. `editing` is empty for a new entry, one row to edit an entry, or every row of a
    /// receipt to edit that receipt. `initialType` picks Expense or Income for a new manual entry.
    case addEntry(mode: AddEntryMode, editing: [TransactionDTO], initialType: TransactionType)
    /// 07 Choose month, for the month shown on that tab (`router.homeMonth` or `router.budgetsMonth`).
    case chooseMonth(AppTab)
    /// 17 Plan editor for a `yyyy-MM` month. `startingCategory` scrolls to and focuses that category.
    case planEditor(month: String, startingCategory: String?)
    /// 20 Month-end check for a past `yyyy-MM` month.
    case monthEndCheck(month: String)
    /// Sign in again after the session expired (`store.requiresSignIn`).
    case reauthenticate

    var id: String {
        switch self {
        case let .addEntry(mode, editing, type):
            "add-\(mode.rawValue)-\(type.rawValue)-" + editing.map(\.clientId).joined(separator: ",")
        case let .chooseMonth(tab): "month-\(tab)"
        case let .planEditor(month, category): "plan-\(month)-\(category ?? "")"
        case let .monthEndCheck(month): "end-\(month)"
        case .reauthenticate: "reauthenticate"
        }
    }
}

/// Navigation state for the main shell. Screens read it with `@EnvironmentObject private var router: AppRouter`.
///
/// - Push a screen: `router.push(.receipt(id: id))`
/// - Open Settings: `router.push(.settings)`
/// - Add an entry: `router.addEntry(.chooser)`; edit one: `router.edit([row])`; edit a receipt: `router.edit(rows)`
/// - Open a sheet: `router.present(.planEditor(month: month, startingCategory: nil))`
/// - Close the sheet from anywhere: `router.dismissSheet()` (inside the sheet, `dismiss()` works too)
@MainActor
final class AppRouter: ObservableObject {
    @Published var tab: AppTab = .home
    @Published var homePath: [AppRoute] = []
    @Published var budgetsPath: [AppRoute] = []
    @Published var sheet: AppSheet?
    /// The `yyyy-MM` month Overview shows. Choose month (07) writes it.
    @Published var homeMonth = Finance.month()
    /// The `yyyy-MM` month Budgets shows.
    @Published var budgetsMonth = Finance.month()

    init() {}

    /// The floating tab bar shows only on the two top-level screens.
    var showsTabBar: Bool { (tab == .home ? homePath : budgetsPath).isEmpty }

    /// Pushes a screen on a tab's stack (the visible tab unless `tab` is given).
    func push(_ route: AppRoute, on tab: AppTab? = nil) {
        switch tab ?? self.tab {
        case .home: homePath.append(route)
        case .budgets: budgetsPath.append(route)
        }
    }

    /// Pops the top screen of the visible tab.
    func pop() {
        switch tab {
        case .home: if !homePath.isEmpty { homePath.removeLast() }
        case .budgets: if !budgetsPath.isEmpty { budgetsPath.removeLast() }
        }
    }

    /// Returns the visible tab to its top-level screen.
    func popToRoot() {
        switch tab {
        case .home: homePath = []
        case .budgets: budgetsPath = []
        }
    }

    func present(_ sheet: AppSheet) { self.sheet = sheet }
    func dismissSheet() { sheet = nil }

    /// Opens the Add entry sheet for a new entry.
    func addEntry(_ mode: AddEntryMode = .manual, type: TransactionType = .expense) {
        sheet = .addEntry(mode: mode, editing: [], initialType: type)
    }

    /// Opens the Add entry sheet to edit one entry, or every row of one receipt.
    func edit(_ rows: [TransactionDTO]) {
        guard let first = rows.first else { return }
        sheet = .addEntry(mode: .manual, editing: rows, initialType: first.type)
    }

    /// Switches tab. Tapping the visible tab again returns it to its top-level screen.
    func select(_ tab: AppTab) {
        if self.tab == tab { popToRoot() } else { self.tab = tab }
    }

    /// Clears everything when the signed-in account changes.
    func reset() {
        tab = .home; homePath = []; budgetsPath = []; sheet = nil
        homeMonth = Finance.month(); budgetsMonth = Finance.month()
    }
}
