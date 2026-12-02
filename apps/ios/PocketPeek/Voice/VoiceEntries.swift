import Foundation
import PocketPeekCore

struct VoiceDraft: Codable {
    var transcripts = [""]
    var result: VoiceResult?

    var words: [String] {
        transcripts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    mutating func makeLocalEntry() {
        let heard = words.first ?? ""
        let entry = DraftEntry(type: .expense, amount: 0, category: "Other",
                               description: Finance.apiPrefix(heard, maxUTF16: 120), date: Finance.date())
        result = VoiceResult(intent: "add", heard: heard, entries: [entry])
    }
}

extension AppStore {
    func answerVoiceQuestion(_ question: VoiceQuestion, owner: String, stale: Bool) -> LocalVoiceAnswer? {
        guard !owner.isEmpty, session?.user.id == owner, Finance.validDate(question.from), Finance.validDate(question.to), question.from <= question.to,
              ["total", "list", "over_budget"].contains(question.metric),
              question.category.map({ categories.contains($0) }) ?? true else { return nil }
        let from = question.metric == "over_budget" ? String(question.to.prefix(7)) + "-01" : question.from
        let entries = transactions.filter { $0.type == .expense && $0.date >= from && $0.date <= question.to && (question.category == nil || $0.category == question.category) }
        var grouped: [String: Int64] = [:]
        for entry in entries { grouped[entry.category] = boundedSum(grouped[entry.category] ?? 0, entry.amountKyat) }
        let totals: [VoiceCategoryTotal]
        if question.metric == "over_budget" {
            let askedMonth = String(question.to.prefix(7))
            let plan = monthPlans.first { $0.month == askedMonth }
            let limits = plan?.shares ?? (askedMonth == Finance.month() ? snapshot?.budgets ?? [] : [])
            totals = limits.filter { question.category == nil || $0.category == question.category }
                .map { VoiceCategoryTotal(category: $0.category, amount: grouped[$0.category] ?? 0, limit: Finance.roundedKyat($0.limit)) }
                .sorted { $0.over == $1.over ? $0.amount > $1.amount : $0.over }
        } else {
            totals = grouped.map { VoiceCategoryTotal(category: $0.key, amount: $0.value, limit: nil) }.sorted { $0.amount > $1.amount }
        }
        return LocalVoiceAnswer(metric: question.metric, from: from, to: question.to,
                                total: entries.reduce(0) { boundedSum($0, $1.amountKyat) }, categories: totals, entries: entries, stale: stale)
    }
    private func boundedSum(_ left: Int64, _ right: Int64) -> Int64 {
        let sum = left.addingReportingOverflow(right)
        return sum.overflow ? Finance.maxKyat : min(sum.partialValue, Finance.maxKyat)
    }
}

struct VoiceCategoryTotal: Identifiable {
    var category: String
    var amount: Int64
    var limit: Int64?
    var id: String { category }
    var over: Bool { limit.map { amount > $0 } ?? false }
}
struct LocalVoiceAnswer {
    var metric: String
    var from: String
    var to: String
    var total: Int64
    var categories: [VoiceCategoryTotal]
    var entries: [TransactionDTO]
    var stale: Bool
}
