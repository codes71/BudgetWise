import SwiftUI
import PocketPeekCore

/// 04 Get started, 05 First income. Shown while `store.needsOnboarding` is true (right after registering).
///
/// Step 1 sets the language and the digits and offers the Burmese voice download. Step 2 saves ONE income
/// entry dated today (`StartingIncome.save`), as the old onboarding did. Every way out, saving or skipping,
/// clears `store.needsOnboarding`.
struct OnboardingFlow: View {
    /// The page the flow opens on. The debug gallery uses it to show one page directly.
    enum Page: Hashable { case getStarted, firstIncome }

    @EnvironmentObject private var store: AppStore
    @State private var path: [Page]
    @State private var income = StartingIncome()
    @State private var owner = ""
    /// Set when the draft's entry is already in the ledger (the app closed between saving and finishing).
    @State private var alreadySaved = false

    init(start: Page = .getStarted) {
        _path = State(initialValue: start == .firstIncome ? [.firstIncome] : [])
    }

    var body: some View {
        NavigationStack(path: $path) {
            GetStartedScreen(onContinue: advance, onSkip: finish)
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: Page.self) { _ in
                    FirstIncomeScreen(income: $income, owner: owner, onFinish: finish)
                }
        }
        .task { restoreIncome() }
        .onChange(of: income.amount) { persist() }
        .onChange(of: income.source) { persist() }
    }

    private func advance() {
        if alreadySaved { finish() } else { path = [.firstIncome] }
    }

    private func finish() { store.needsOnboarding = false }

    private func restoreIncome() {
        guard owner.isEmpty, let id = store.session?.user.id else { return }
        owner = id
        guard let saved = store.loadDraft(StartingIncome.self, owner: id, key: StartingIncome.draftKey) else { return }
        if store.transactions.contains(where: { $0.clientId == saved.clientID }) {
            alreadySaved = true
            store.clearDraft(owner: id, key: StartingIncome.draftKey)
        } else {
            income = saved
            // The old screen kept the amount as typed text; the keypad works on plain digits.
            income.amount = Keypad.normalized(saved.amount)
        }
    }

    private func persist() {
        guard !owner.isEmpty, owner == store.session?.user.id, !alreadySaved else { return }
        store.saveDraft(income, owner: owner, key: StartingIncome.draftKey)
    }
}

#Preview { OnboardingFlow() }
