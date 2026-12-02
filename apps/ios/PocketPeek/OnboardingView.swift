import SwiftUI
import PocketPeekCore

private struct StartingIncome: Codable {
    var clientID = UUID().uuidString.lowercased()
    var amount = ""
    var source = "Salary"
}

struct OnboardingView: View {
    @EnvironmentObject private var store: AppStore
    @State private var path: [Destination] = []
    @State private var income = StartingIncome()
    @State private var owner = ""
    @State private var saving = false
    @State private var savedAmount: Int64?
    @State private var problem: String?
    @State private var choosingSource = false
    @FocusState private var amountFocused: Bool

    private enum Destination: Hashable { case income, voice }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 12) {
                        BrandMark(size: 44)
                        Text(store.text("Your ledger is ready", "သင့်ငွေစာရင်း အဆင်သင့်ဖြစ်ပါပြီ"))
                            .font(store.journalFont(.title, weight: .bold)).foregroundStyle(PeekTheme.ink)
                            .accessibilityAddTraits(.isHeader)
                    }
                    .padding(22).frame(maxWidth: .infinity, alignment: .leading)
                    .background(PeekTheme.wash, in: RoundedRectangle(cornerRadius: 21))
                    if let savedAmount {
                        setupRow("checkmark.circle", store.text("Income added", "ဝင်ငွေထည့်ပြီးပါပြီ"),
                                 store.money(savedAmount), opens: false)
                    } else {
                        NavigationLink(value: Destination.income) {
                            setupRow("tray.and.arrow.down", store.text("Add your first income", "ပထမဆုံး ဝင်ငွေထည့်ပါ"),
                                     store.text("Start with what came in today.", "ဒီနေ့ ရရှိတဲ့ ဝင်ငွေနဲ့ စတင်ပါ။"))
                        }.buttonStyle(.plain)
                    }
                    Divider()
                    NavigationLink(value: Destination.voice) {
                        setupRow("mic", store.text("Burmese voice entry", "မြန်မာအသံဖြင့် စာရင်းထည့်ရန်"),
                                 store.text("Record an entry on your iPhone.", "iPhone မှာ အသံသွင်းပြီး စာရင်းထည့်ပါ။"))
                    }.buttonStyle(.plain)
                    Divider()
                    Text(store.text("Both steps are optional. You can set them up later.", "နှစ်ခုစလုံးကို နောက်မှ လုပ်နိုင်ပါတယ်။"))
                        .font(.subheadline).foregroundStyle(PeekTheme.muted)
                }
                .padding(.horizontal, 20).padding(.vertical, 12)
                .frame(maxWidth: 560).frame(maxWidth: .infinity)
            }
            .background(PeekTheme.ground)
            .navigationTitle(store.text("Get started", "စတင်ပါ"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(store.text("Done", "ပြီးပြီ")) { store.needsOnboarding = false }
                }
            }
            .navigationDestination(for: Destination.self) { target in
                switch target {
                case .income: incomeForm
                case .voice: VoiceView()
                }
            }
        }
        .interactiveDismissDisabled(saving)
        .task { restoreIncome() }
        .onChange(of: income.amount) { persist() }
        .onChange(of: income.source) { persist() }
    }

    private func setupRow(_ symbol: String, _ title: String, _ detail: String, opens: Bool = true) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.title3).foregroundStyle(PeekTheme.accent)
                .frame(width: 30).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline).foregroundStyle(PeekTheme.ink)
                Text(detail).font(.subheadline).foregroundStyle(PeekTheme.muted)
            }
            Spacer()
            if opens { Image(systemName: "chevron.right").font(.caption).foregroundStyle(PeekTheme.muted).accessibilityHidden(true) }
        }
        .frame(minHeight: 48).contentShape(Rectangle()).accessibilityElement(children: .combine)
    }

    private var incomeForm: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 17) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(store.text("Income amount", "ဝင်ငွေ ပမာဏ")).font(.subheadline.weight(.semibold))
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        TextField(store.text("Amount", "ပမာဏ"), text: $income.amount, prompt: Text(store.myanmarDigits ? "၀" : "0"))
                            .font(store.journalFont(.largeTitle, weight: .bold)).monospacedDigit()
                            .keyboardType(.numbersAndPunctuation).focused($amountFocused)
                            .accessibilityLabel(store.text("Income amount in kyat", "ဝင်ငွေ ပမာဏ ကျပ်"))
                        Text("Ks").font(.title3.weight(.semibold)).foregroundStyle(PeekTheme.accent)
                    }
                }
                .padding(20).frame(maxWidth: .infinity, alignment: .leading)
                .background(PeekTheme.wash, in: RoundedRectangle(cornerRadius: 18))
                Button {
                    amountFocused = false
                    choosingSource.toggle()
                } label: {
                    setupRow("tray.and.arrow.down", store.text("Source", "ရင်းမြစ်"), localized(income.source))
                }.buttonStyle(.plain)
                Divider()
                if choosingSource {
                    ForEach(["Salary", "Shop", "Family", "Other"], id: \.self) { source in
                        Button {
                            income.source = source
                            choosingSource = false
                        } label: {
                            HStack {
                                Text(localized(source))
                                Spacer()
                                if income.source == source { Image(systemName: "checkmark").foregroundStyle(PeekTheme.accent) }
                            }.frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(income.source == source ? .isSelected : [])
                        Divider()
                    }
                }
                Text(store.text("This entry will be dated today.", "ဤစာရင်းကို ယနေ့ရက်စွဲဖြင့် သိမ်းပါမည်။"))
                    .font(.subheadline).foregroundStyle(PeekTheme.muted)
                if let problem { NoticeView(message: problem) }
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            .frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
        .background(PeekTheme.ground).disabled(saving)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(store.text("First income", "ပထမဆုံး ဝင်ငွေ"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(saving)
        .safeAreaInset(edge: .bottom) {
            Button(action: saveIncome) {
                if saving { ProgressView() }
                else { Text(store.text("Save income", "ဝင်ငွေ သိမ်းမည်")) }
            }.buttonStyle(PeekButtonStyle())
                .disabled(saving || owner.isEmpty || Finance.parseKyat(income.amount) == nil)
                .padding(.horizontal, 20).padding(.vertical, 10)
                .frame(maxWidth: 560).frame(maxWidth: .infinity).background(PeekTheme.ground)
        }
    }

    private func localized(_ source: String) -> String {
        switch source {
        case "Salary": return store.text("Salary", "လစာ")
        case "Shop": return store.text("Shop", "ဆိုင်")
        case "Family": return store.text("Family", "မိသားစု")
        default: return store.text("Other", "အခြား")
        }
    }

    private func restoreIncome() {
        guard owner.isEmpty, let id = store.session?.user.id else { return }
        owner = id
        guard let saved = store.loadDraft(StartingIncome.self, owner: id, key: "onboarding-income") else { return }
        if let existing = store.transactions.first(where: { $0.clientId == saved.clientID }) {
            savedAmount = existing.amountKyat
            store.clearDraft(owner: id, key: "onboarding-income")
        } else { income = saved }
    }

    private func persist() {
        guard !owner.isEmpty, owner == store.session?.user.id, savedAmount == nil, !saving else { return }
        store.saveDraft(income, owner: owner, key: "onboarding-income")
    }

    private func saveIncome() {
        guard !saving, savedAmount == nil, owner == store.session?.user.id, let amount = Finance.parseKyat(income.amount) else { return }
        saving = true
        amountFocused = false
        let input = TransactionInput(clientId: income.clientID, type: .income, amount: amount,
                                     category: "Income", description: localized(income.source), date: Finance.date())
        Task {
            defer { saving = false }
            do {
                try await store.save([input], owner: owner)
                guard owner == store.session?.user.id else { return }
                store.clearDraft(owner: owner, key: "onboarding-income")
                savedAmount = amount
                path.removeAll()
            } catch { problem = error.localizedDescription }
        }
    }
}
