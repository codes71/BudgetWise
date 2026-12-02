import Foundation
import PocketPeekCore

struct MonthlyLedgerBalance {
    let income: Int64
    let spending: Int64
    let carryover: Int64?

    var netActivity: Int64 { income - spending }

    /// An unconfirmed carryover leaves the remaining balance unknown.
    var remainingBalance: Int64? { carryover.map { netActivity + $0 } }
}

enum BudgetCategory: Hashable {
    case named(String)
    case everythingElse
}

struct BudgetAllocation {
    let category: BudgetCategory
    let limit: Int64
    let spent: Int64

    var left: Int64 { limit - spent }
}

extension AppStore {
    func ledgerBalance(in month: String) -> MonthlyLedgerBalance {
        let entries = transactions.filter { $0.date.hasPrefix(month) }
        return MonthlyLedgerBalance(
            income: amount(entries, type: .income),
            spending: amount(entries, type: .expense),
            carryover: snapshot?.carriedOver(in: month) ?? (isDemo ? 0 : nil)
        )
    }

    func categoryAllocations(for plan: MonthPlan) -> [BudgetAllocation] {
        let expenses = transactions.filter { $0.type == .expense && $0.date.hasPrefix(plan.month) }
        let spending = Dictionary(grouping: expenses, by: \.category).mapValues { amount($0, type: .expense) }
        let categories = Set(plan.shares.map(\.category))
        var allocations = plan.shares.map { share in
            BudgetAllocation(category: .named(share.category), limit: Finance.roundedKyat(share.limit) ?? 0,
                             spent: spending[share.category, default: 0])
        }
        allocations.sort { lhs, rhs in
            let overLimit = lhs.left < 0
            if overLimit != (rhs.left < 0) { return overLimit }
            return lhs.spent > rhs.spent
        }

        let total = Finance.roundedKyat(plan.total) ?? 0
        let remaining = allocations.reduce(total) { max(0, $0 - $1.limit) }
        let otherSpent = amount(expenses.filter { !categories.contains($0.category) }, type: .expense)
        if remaining > 0 || otherSpent > 0 {
            allocations.append(BudgetAllocation(category: .everythingElse, limit: remaining, spent: otherSpent))
        }
        return allocations
    }

    /// A new plan starts with the prior month's new money, checked cash, and saved split.
    func startingPlan(for month: String) -> MonthPlanInput {
        let previous = monthPlans.first { $0.month == previousBudgetMonth(month) }
        let split = previous?.shares ?? snapshot?.budgets ?? []
        let shares = split.filter { $0.category != "Income" && $0.limit > 0 }.map {
            MonthShare(category: $0.category, limit: Finance.roundedKyat($0.limit) ?? 0)
        }
        return MonthPlanInput(
            newMoney: previous.flatMap { Finance.roundedKyat($0.newMoney) } ?? 0,
            carriedOver: previous?.endCheck.flatMap { Finance.roundedKyat($0.onHand) } ?? 0,
            shares: shares
        )
    }

    /// Average over active months among the previous three, requiring at least two with expenses.
    func averageCategorySpending(_ category: String, before month: String) -> Int64? {
        let expenses = transactions.filter { $0.type == .expense }
        var prior = month
        var active: Set<String> = []
        for _ in 0..<3 {
            prior = previousBudgetMonth(prior)
            if expenses.contains(where: { $0.date.hasPrefix(prior) }) { active.insert(prior) }
        }
        guard active.count >= 2 else { return nil }
        let categoryExpenses = expenses.filter { $0.category == category && active.contains(String($0.date.prefix(7))) }
        let sum = amount(categoryExpenses, type: .expense)
        guard sum > 0 else { return nil }
        let count = Int64(active.count)
        let mean = (sum + count / 2) / count
        return mean >= 1_000 ? (mean + 500) / 1_000 * 1_000 : mean
    }
}

private func previousBudgetMonth(_ month: String) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let components = month.split(separator: "-").compactMap { Int($0) }
    guard components.count == 2,
          let start = calendar.date(from: DateComponents(year: components[0], month: components[1], day: 1)),
          let previous = calendar.date(byAdding: .month, value: -1, to: start) else { return month }
    let parts = calendar.dateComponents([.year, .month], from: previous)
    return String(format: "%04d-%02d", parts.year ?? 2000, parts.month ?? 1)
}
