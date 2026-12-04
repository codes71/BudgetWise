#if DEBUG
import SwiftUI
import PocketPeekCore

/// Debug-gallery states of the Budgets and Settings screens (`-ui-screen <name>`). Each sets up the router
/// and, where the demo ledger has no such state, changes the in-memory ledger only (nothing is saved).
@MainActor
enum BudgetGallery {
    /// The gallery names this file handles.
    static let names: Set<String> = [
        "budgets-past", "budgets-checked", "budgets-future", "budgets-due", "category-else",
        "plan-editor-over", "plan-editor-error", "plan-editor-zero", "plan-editor-new", "plan-editor-category",
        "month-end-ready", "month-end-more", "month-end-less", "month-end-zero", "month-end-empty", "month-end-invalid",
        "month-end-saving", "month-end-checked",
        "settings-accounts", "settings-denied", "settings-downloading", "settings-voice-failed", "settings-signin",
        "delete-account-empty", "delete-account-wrong", "delete-account-busy"
    ]

    static func prepare(_ name: String, store: AppStore, router: AppRouter) {
        let month = Finance.month()
        let previous = BudgetMonth.before(month)
        switch name {
        case "budgets-past":
            addPreviousPlan(store, checked: false)
            router.tab = .budgets; router.budgetsMonth = previous
        case "budgets-checked":
            addPreviousPlan(store, checked: true)
            router.tab = .budgets; router.budgetsMonth = previous
        case "budgets-future":
            router.tab = .budgets; router.budgetsMonth = BudgetMonth.after(month)
        case "budgets-due":
            addPreviousPlan(store, checked: false)
            router.tab = .budgets
        case "category-else":
            router.tab = .budgets
            router.budgetsPath = [.categoryEntries(month: month, category: .everythingElse)]
        case "plan-editor-over", "plan-editor-error", "plan-editor-zero":
            router.tab = .budgets
            router.present(.planEditor(month: month, startingCategory: nil))
        case "plan-editor-new":
            addPreviousPlan(store, checked: true)
            router.tab = .budgets
            router.present(.planEditor(month: BudgetMonth.after(month), startingCategory: nil))
        case "plan-editor-category":
            router.tab = .budgets
            let first = store.monthPlans.first { $0.month == month }?.shares.first?.category
            router.present(.planEditor(month: month, startingCategory: first))
        case "month-end-checked":
            addPreviousPlan(store, checked: true)
            router.tab = .budgets
            router.present(.monthEndCheck(month: previous))
        case _ where name.hasPrefix("month-end-"):
            addPreviousPlan(store, checked: false)
            router.tab = .budgets
            router.present(.monthEndCheck(month: previous))
        case "settings-accounts":
            let long = "a.very.long.email.address.for.one.person.with.many.parts@a-very-long-company-domain-name.example.com"
            store.accounts = [store.session].compactMap { $0 } + [
                AuthGrant(token: "", expiresAt: "", user: User(id: "gallery-2", email: "thiri@example.com", fullName: "Thiri")),
                AuthGrant(token: "", expiresAt: "", user: User(id: "gallery-3", email: long))
            ]
            router.homePath = [.settings]
        case "settings-signin":
            store.requiresSignIn = true
            router.homePath = [.settings]
        case "settings-denied", "settings-downloading", "settings-voice-failed":
            router.homePath = [.settings]
        case "delete-account-busy":
            store.deleting = true
            router.homePath = [.settings, .deleteAccount]
        case "delete-account-empty", "delete-account-wrong":
            router.homePath = [.settings, .deleteAccount]
        default: break
        }
    }

    /// The fixtures only hold a plan for the current month. This adds last month's plan in memory, copied from
    /// the current one (or a small default), so past-month and month-end states can be drawn.
    private static func addPreviousPlan(_ store: AppStore, checked: Bool) {
        let month = Finance.month()
        let previous = BudgetMonth.before(month)
        guard var snapshot = store.snapshot else { return }
        let current = snapshot.monthPlans.first { $0.month == month }
        var plan = MonthPlan(month: previous, newMoney: current?.newMoney ?? 600_000, carriedOver: 0,
                             shares: current?.shares ?? [Budget(category: "Groceries", limit: 160_000), Budget(category: "Transport", limit: 70_000)])
        if checked {
            let spent = store.budgetSpent(in: previous)
            let total = Finance.roundedKyat(plan.total) ?? 0
            plan.endCheck = EndCheck(onHand: Double(max(0, total - spent) / 2), checkedAt: Finance.timestamp())
        }
        snapshot.monthPlans.removeAll { $0.month == previous }
        snapshot.monthPlans.append(plan)
        store.snapshot = snapshot
    }
}
#endif
