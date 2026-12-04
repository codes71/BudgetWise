import SwiftUI
import PocketPeekCore

/// Account setup resumes on the first-income screen if the active account has a draft.
struct OnboardingFlow: View {
    /// The page the flow opens on. The debug gallery uses it to show one page directly.
    enum Page: Hashable { case getStarted, firstIncome }

    @EnvironmentObject private var store: AppStore
    @State private var path: [Page]
    @State private var income = StartingIncome()
    @State private var owner = ""
    /// Set when the draft's entry is already in the ledger (the app closed between saving and finishing).
    @State private var alreadySaved = false
    @State private var finishing = false

    init(start: Page = .getStarted) {
        _path = State(initialValue: start == .firstIncome ? [.firstIncome] : [])
    }

    var body: some View {
        NavigationStack(path: $path) {
            GetStartedScreen(onContinue: advance, onSkip: finish)
                .disabled(finishing)
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: Page.self) { _ in
                    FirstIncomeScreen(income: $income, owner: owner)
                }
        }
        .task { restoreIncome() }
        .onChange(of: income.amount) { persist() }
        .onChange(of: income.source) { persist() }
    }

    private func advance() {
        if alreadySaved { finish() } else { path = [.firstIncome] }
    }

    private func finish() {
        guard !finishing, let activeOwner = store.session?.user.id else { return }
        guard owner.isEmpty || owner == activeOwner else { return }
        finishing = true
        Task {
            defer { finishing = false }
            do { try await store.finishOnboarding(owner: activeOwner) }
            catch { if store.session?.user.id == activeOwner { store.error = error.localizedDescription } }
        }
    }

    private func restoreIncome() {
        guard owner.isEmpty, let id = store.session?.user.id else { return }
        owner = id
        guard let saved = store.loadDraft(StartingIncome.self, owner: id, key: StartingIncome.draftKey) else { return }
        if store.transactions.contains(where: { $0.clientId == saved.clientID }) {
            alreadySaved = true
            finish()
        } else {
            income = saved
            // The old screen kept the amount as typed text; the keypad works on plain digits.
            income.amount = Keypad.normalized(saved.amount)
            path = [.firstIncome]
        }
    }

    private func persist() {
        guard store.needsOnboarding || store.isDemo, !owner.isEmpty, owner == store.session?.user.id,
              !alreadySaved, !finishing else { return }
        store.saveDraft(income, owner: owner, key: StartingIncome.draftKey)
    }
}

#Preview { OnboardingFlow() }
