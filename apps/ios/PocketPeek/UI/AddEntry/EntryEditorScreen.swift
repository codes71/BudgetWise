import SwiftUI
import UIKit
import PocketPeekCore

/// 11 Entry editor: keypad amount, details card, save. `editing` is the saved entry being changed.
///
/// A new entry is saved as a draft on every change and restored the next time the editor opens
/// (one draft for Expense and one for Income). Saving goes through `EntryDraft.save`.
struct EntryEditorScreen: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.addEntryActions) private var flow
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    var editing: TransactionDTO? = nil
    var initialType: TransactionType = .expense

    @State private var draft = EntryDraft()
    @State private var owner = ""
    @State private var loaded = false
    @State private var saving = false
    @State private var receiptBaseline: [TransactionDTO] = []
    @State private var error: String?
    @State private var restoredDraft = false
    @State private var pastExpenses: [TransactionDTO] = []
    @State private var amountRejected = false
    @State private var rejectionCount = 0
    @State private var savedCount = 0
    @State private var showDelete = false
    @State private var showCancel = false
    @State private var showDate = false
    @State private var showCategories = false
    @State private var editingItem: EntryItemTarget?
    @FocusState private var descriptionFocused: Bool

    private var amount: Int64? { Finance.parseKyat(draft.amount) }
    private var trimmedDescription: String { draft.description.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var hasInput: Bool { !draft.amount.isEmpty || !trimmedDescription.isEmpty || !draft.items.isEmpty }
    /// Input that Cancel would lose or leave behind: anything typed for a new entry, any change to a saved one.
    private var hasUnsaved: Bool {
        guard let editing else { return hasInput }
        return draft.type != editing.type || amount != editing.amountKyat || draft.category != editing.category
            || draft.description != editing.description || draft.date != editing.date || draft.items != (editing.items ?? [])
    }
    private var canSave: Bool { !saving && !owner.isEmpty && amount != nil && !trimmedDescription.isEmpty }
    private var forced: Bool { AddEntryForced.state != nil }

    /// The keypad and the hero always see plain digits, whatever an older draft stored.
    private var digits: Binding<String> {
        Binding(get: { Keypad.normalized(draft.amount) }, set: { draft.amount = $0 })
    }

    private var title: String {
        editing != nil ? store.text("Edit entry", "စာရင်းပြင်မည်") : store.text("New entry", "စာရင်းအသစ်")
    }

    private var saveTitle: String {
        if editing != nil { return store.text("Save changes", "အပြောင်းအလဲများသိမ်းမည်") }
        return draft.type == .income ? store.text("Save income", "ဝင်ငွေသိမ်းမည်") : store.text("Save expense", "အသုံးစရိတ်သိမ်းမည်")
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                header
                detailsCard.padding(.horizontal, PP.Space.screen)
                extras
            }
            .padding(.bottom, PP.Space.s)
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollBounceBehavior(.basedOnSize)
        .background { keyInput }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .ppSheetNavBar(title, cancelTitle: store.text("Cancel", "မလုပ်တော့ပါ"), onCancel: cancel) { navActions }
        .disabled(saving)
        .interactiveDismissDisabled(saving || hasUnsaved)
        .sensoryFeedback(.success, trigger: savedCount)
        .sensoryFeedback(.warning, trigger: rejectionCount)
        .task { load() }
        .task(id: rejectionCount) {
            guard amountRejected else { return }
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { amountRejected = false }
        }
        .onChange(of: draft.type) { _, _ in persist() }
        .onChange(of: draft.amount) { _, _ in amountRejected = false; persist() }
        .onChange(of: draft.description) { _, text in limitDescription(text); persist() }
        .onChange(of: draft.category) { _, _ in persist() }
        .onChange(of: draft.date) { _, _ in persist() }
        .onChange(of: draft.items) { _, _ in persist() }
        .sheet(isPresented: $showDate) {
            EntryDateSheet(date: draft.date) { draft.date = $0 }
        }
        .sheet(isPresented: $showCategories) {
            NavigationStack {
                EntryCategoryPicker(title: store.text("Category", "အမျိုးအစား"), current: draft.category) { draft.category = $0 }
            }
        }
        .sheet(item: $editingItem) { target in
            if draft.items.indices.contains(target.index) {
                EntryItemEditSheet(item: draft.items[target.index]) { updated in
                    guard draft.items.indices.contains(target.index) else { return }
                    var items = draft.items
                    items[target.index] = updated
                    draft.updateItems(items)
                } onRemove: {
                    guard draft.items.indices.contains(target.index) else { return }
                    var items = draft.items
                    items.remove(at: target.index)
                    draft.updateItems(items)
                }
            }
        }
        .confirmationDialog(store.text("Delete this entry?", "ဒီစာရင်းကို ဖျက်မလား"), isPresented: $showDelete, titleVisibility: .visible) {
            Button(store.text("Delete", "ဖျက်မည်"), role: .destructive) {
                guard let editing else { return }
                Task { await store.delete([editing], owner: owner); close() }
            }
            Button(store.text("Keep entry", "စာရင်းထားမည်"), role: .cancel) {}
        }
        .confirmationDialog(editing == nil ? store.text("Discard this draft?", "ဒီမူကြမ်းကို ဖျက်မလား")
                                           : store.text("Discard your changes?", "ပြင်ထားတာတွေကို ဖျက်မလား"),
                            isPresented: $showCancel, titleVisibility: .visible) {
            if editing == nil {
                Button(store.text("Keep draft for later", "မူကြမ်းကို နောက်မှဆက်ရေးမည်")) { close() }
                Button(store.text("Discard draft", "မူကြမ်းဖျက်မည်"), role: .destructive) {
                    if !forced { store.clearDraft(owner: owner, key: EntryDraft.key(for: draft.type)) }
                    close()
                }
            } else {
                Button(store.text("Discard changes", "အပြောင်းအလဲများ ဖျက်မည်"), role: .destructive) { close() }
            }
            Button(store.text("Keep editing", "ဆက်ပြင်မည်"), role: .cancel) {}
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: 14) {
            SegmentedPill(selection: typeSelection, options: [
                (TransactionType.expense, store.text("Expense", "အသုံးစရိတ်")),
                (TransactionType.income, store.text("Income", "ဝင်ငွေ"))
            ])
            .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : 232)
            VStack(spacing: 2) {
                MonoLabel(store.text("Amount · Kyat", "ပမာဏ · ကျပ်"))
                MoneyText(store.money(amount ?? 0), variant: .hero,
                          spokenLabel: store.text("Amount in kyat", "ကျပ်ငွေပမာဏ") + ", " + (amount.map { store.money($0) } ?? store.text("empty", "မထည့်ရသေးပါ")))
                    .opacity(amount == nil ? 0.32 : 1)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture { descriptionFocused = false }
                    .contextMenu {
                        Button(store.text("Paste", "ကူးထည့်မည်"), systemImage: "doc.on.clipboard") { paste(UIPasteboard.general.string ?? "") }
                        if let amount {
                            Button(store.text("Copy", "ကူးယူမည်"), systemImage: "doc.on.doc") { UIPasteboard.general.string = String(amount) }
                        }
                    }
                    .accessibilityIdentifier("entry-amount")
                if amountRejected {
                    Text(store.text("Enter a whole kyat amount greater than zero.", "သုညထက် ပိုသော ကျပ်ငွေပမာဏ အပြည့်ကို ထည့်ပါ။"))
                        .ppText(.secondary, color: PP.Color.clay)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, PP.Space.screenText)
        .padding(.top, 10)
        .padding(.bottom, 18)
    }

    private var typeSelection: Binding<TransactionType> {
        Binding(get: { draft.type }, set: { type in
            guard draft.type != type, loaded else { return }
            descriptionFocused = false
            if editing == nil {
                // Each type keeps its own draft: park this one, then open the other.
                if !forced, !store.saveDraft(draft, owner: owner, key: EntryDraft.key(for: draft.type)) { return }
                draft = newDraft(type: type)
            } else {
                draft.type = type
            }
        })
    }

    // MARK: Details card

    private var detailsCard: some View {
        PPCard {
            LabeledRow(store.text("For", "အကြောင်းအရာ")) {
                TextField(store.text("What was it for?", "ဘာအတွက်လဲ"), text: $draft.description, axis: .vertical)
                    .lineLimit(1...3)
                    .ppFieldText(.body, burmese: draft.description.hasMyanmarScript ? true : nil)
                    .focused($descriptionFocused)
                    .padding(.vertical, 8)
                    .submitLabel(.done)
                    .accessibilityLabel(store.text("Description", "အကြောင်းအရာ"))
                    .accessibilityIdentifier("entry-description")
            }
            if draft.type == .expense { categoryBlock } else { incomeBlock }
            Button {
                descriptionFocused = false
                showDate = true
            } label: {
                LabeledRow(store.text("When", "ရက်စွဲ"), showsDivider: false) {
                    Text(store.entryDateTitle(draft.date)).ppText(.body)
                } trailing: {
                    Image(systemName: "calendar").font(.system(size: 16, weight: .regular))
                        .foregroundStyle(PP.Color.muted).accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(store.text("Choose date", "ရက်စွဲရွေးပါ"))
        }
    }

    /// The categories shown as chips: Food and Transport first (as before), then the rest, at most twelve.
    /// The chosen one is always among them; "All" opens the full list.
    private var quickCategories: [String] {
        let all = store.categories.filter { $0 != "Income" }
        let preferred = ["Food and Drink Item", "Transport"].filter(all.contains)
        var quick = Array((preferred + all.filter { !preferred.contains($0) }).prefix(12))
        if !quick.contains(draft.category) { quick.insert(draft.category, at: 0) }
        return quick
    }

    private var categoryBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                MonoLabel(store.text("Category", "အမျိုးအစား"))
                Spacer(minLength: 8)
                TextButton(store.text("All", "အားလုံး"), style: .secondaryMedium) {
                    descriptionFocused = false
                    showCategories = true
                }
                // 44pt to tap, the height of its text to lay out.
                .padding(.vertical, -13)
                .accessibilityLabel(store.text("All categories", "အမျိုးအစားအားလုံး"))
            }
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(quickCategories, id: \.self) { category in
                            Chip(store.categoryTitle(category), isSelected: draft.category == category) { draft.category = category }
                                .frame(maxWidth: 240)
                                .id(category)
                        }
                    }
                    .padding(.horizontal, PP.Space.card)
                }
                // The row runs to the card's edges so chips slide under them, not under a gap.
                .padding(.horizontal, -PP.Space.card)
                .onChange(of: draft.category) { _, category in proxy.scrollTo(category, anchor: .center) }
            }
        }
        .padding(.top, 14)
        .padding(.bottom, 10)
        .overlay(alignment: .bottom) { PPDivider() }
    }

    private var incomeBlock: some View {
        let sources = [store.text("Salary", "လစာ"), store.text("Shop income", "ဆိုင်ဝင်ငွေ"),
                       store.text("Family support", "မိသားစုထောက်ပံ့ငွေ"), store.text("Other income", "အခြားဝင်ငွေ")]
        return VStack(alignment: .leading, spacing: 10) {
            MonoLabel(store.text("Income source", "ဝင်ငွေရရှိရာ"))
            ChipFlow {
                ForEach(sources, id: \.self) { source in
                    Chip(source, isSelected: draft.description == source) { draft.description = source }
                }
            }
        }
        .padding(.top, 14)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { PPDivider() }
    }

    // MARK: Below the card

    private var recentMatches: [TransactionDTO] {
        let query = trimmedDescription
        return Array(pastExpenses.lazy.filter { entry in
            (query.isEmpty || entry.description.localizedCaseInsensitiveContains(query))
                && !(entry.description.caseInsensitiveCompare(query) == .orderedSame && entry.amountKyat == amount)
        }.prefix(3))
    }

    @ViewBuilder private var extras: some View {
        let matches = draft.type == .expense && editing == nil ? recentMatches : []
        VStack(alignment: .leading, spacing: PP.Space.cardGap) {
            if restoredDraft {
                Banner(.notice, message: store.text("Draft restored. Continue where you left off.", "မူကြမ်း ပြန်ဖွင့်ထားပါသည်။ ရပ်ထားသည့်နေရာမှ ဆက်ရေးနိုင်ပါသည်။"),
                       onDismiss: { restoredDraft = false })
            }
            if !matches.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    MonoLabel(store.text("Recent entries", "လတ်တလော စာရင်းများ")).padding(.horizontal, PP.Space.xs)
                    ChipFlow {
                        ForEach(matches) { row in
                            Chip(row.description) {
                                draft.description = row.description
                                draft.amount = String(row.amountKyat)
                                draft.category = row.category
                                descriptionFocused = false
                            }
                            .frame(maxWidth: 260)
                            .accessibilityHint(store.money(row.amountKyat) + " · " + store.categoryTitle(row.category))
                        }
                    }
                }
            }
            if !draft.items.isEmpty { itemsCard }
            if let transcript = editing?.transcript, !transcript.isEmpty {
                PPCard(verticalPadding: 14) {
                    MonoLabel(store.text("Transcript", "အသံမှတ်တမ်းစာသား"))
                    Text(transcript)
                        .ppText(.body, burmese: transcript.hasMyanmarScript ? true : nil)
                        .padding(.top, 6)
                        .textSelection(.enabled)
                }
            }
            if let editing {
                Text(sourceLabel(editing.source)).ppText(.secondary).padding(.horizontal, PP.Space.xs)
                if let failure = store.snapshot?.transactions.first(where: { $0.id == editing.clientId })?.failureMessage {
                    Banner(.error, message: failure)
                }
            }
        }
        .padding(.horizontal, PP.Space.screen)
        .padding(.top, PP.Space.cardGap)
    }

    private var itemsCard: some View {
        PPCard {
            MonoLabel(store.text("Receipt items", "ပြေစာပစ္စည်းများ")).padding(.top, 14).padding(.bottom, 4)
            ForEach(Array(draft.items.enumerated()), id: \.offset) { index, item in
                EntryItemRow(item: item, showsDivider: true) { quantity in
                    guard draft.items.indices.contains(index) else { return }
                    var items = draft.items
                    items[index].quantity = quantity
                    draft.updateItems(items)
                } onEdit: {
                    descriptionFocused = false
                    editingItem = EntryItemTarget(index: index)
                }
            }
            EntryAddItemRow {
                guard draft.items.count < 100 else { return }
                var items = draft.items
                items.append(EntryItem(name: "", unitPrice: 0))
                draft.updateItems(items)
                editingItem = EntryItemTarget(index: items.count - 1)
            }
            .disabled(draft.items.count >= 100)
        }
    }

    private func sourceLabel(_ source: TransactionSource) -> String {
        switch source {
        case .voice: return store.text("Voice entry", "အသံဖြင့်ထည့်ထားသည်")
        case .scan: return store.text("Scanned entry", "ဓာတ်ပုံဖတ်ထားသည်")
        case .web: return store.text("Web entry", "ဝဘ်မှထည့်ထားသည်")
        case .manual: return store.text("Typed entry", "ရိုက်ထည့်ထားသည်")
        }
    }

    // MARK: Bars

    @ViewBuilder private var navActions: some View {
        if editing != nil {
            IconCircleButton(.trash, label: store.text("Delete entry", "စာရင်းဖျက်မည်")) { showDelete = true }
        } else if let switchTo = flow.switchTo {
            IconCircleButton(.camera, label: store.text("Scan a receipt", "ပြေစာဖတ်မည်")) { switchTo(.scan) }
                .accessibilityIdentifier("add-scan")
            IconCircleButton(.microphone, label: store.text("Say it", "အသံဖြင့်ထည့်မည်")) { switchTo(.voice) }
                .accessibilityIdentifier("add-voice")
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 0) {
            if let error {
                Banner(.error, message: error, onDismiss: { self.error = nil })
                    .padding(.horizontal, PP.Space.screen)
                    .padding(.top, PP.Space.s)
            }
            PrimaryButton(saveTitle, isLoading: saving) { Task { await save() } }
                .disabled(!canSave)
                .accessibilityIdentifier("entry-save")
                .padding(.horizontal, PP.Space.screen)
                .padding(.top, error == nil ? 16 : PP.Space.s)
                .padding(.bottom, 12)
            // The system keyboard replaces the keypad while the description is being typed.
            if !descriptionFocused {
                Keypad(digits: digits, myanmarDigits: store.myanmarDigits)
            }
        }
        .background(PP.Color.paper)
    }

    /// Hardware keyboard and Command-V for the amount (no system keyboard is shown for it).
    private var keyInput: some View {
        AmountKeyInput(isActive: loaded && !descriptionFocused && !showDate && !showCategories && editingItem == nil && !saving,
                       hasText: !draft.amount.isEmpty,
                       onInsert: { text in
                           var value = digits.wrappedValue
                           for character in text {
                               guard let key = KyatDigitsField.digitKey(character) else { continue }
                               value = Keypad.appending(key, to: value)
                           }
                           if value != digits.wrappedValue { digits.wrappedValue = value }
                       },
                       onDelete: { digits.wrappedValue = String(digits.wrappedValue.dropLast()) },
                       onPaste: paste)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
    }

    // MARK: Behaviour

    private func load() {
        guard !loaded, let id = store.session?.user.id else { return }
        owner = id
        if let editing {
            if let receipt = editing.receiptId { receiptBaseline = store.transactions.filter { $0.receiptId == receipt } }
            draft = EntryDraft(type: editing.type, amount: String(editing.amountKyat), category: editing.category,
                               description: editing.description, date: editing.date, items: editing.items ?? [])
        } else {
            draft = newDraft(type: initialType)
            var seen = Set<String>()
            pastExpenses = store.transactions.filter { row in
                let key = row.description.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return row.type == .expense && !key.isEmpty && seen.insert(key).inserted
            }
        }
        // An older draft may hold grouped or invalid text: keep only what the keypad could have typed.
        draft.amount = Keypad.normalized(draft.amount)
        loaded = true
    }

    private func newDraft(type: TransactionType) -> EntryDraft {
        restoredDraft = false
        #if DEBUG
        if let sample = AddEntryDebug.editorDraft(type: type, store: store) {
            restoredDraft = AddEntryForced.state == "restored"
            return sample
        }
        #endif
        let restored = EntryDraft.restore(type: type, owner: owner, store: store)
        restoredDraft = !restored.amount.isEmpty || !restored.description.isEmpty || !restored.items.isEmpty
            || restored.date != Finance.date()
        return restored
    }

    private func persist() {
        guard loaded, editing == nil, !forced else { return }
        store.saveDraft(draft, owner: owner, key: EntryDraft.key(for: draft.type))
    }

    /// The service allows 200 UTF-16 units on one line. Return ends typing instead of adding a line.
    private func limitDescription(_ text: String) {
        let hadBreak = text.contains("\n")
        var cleaned = text
        if hadBreak {
            cleaned = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        }
        cleaned = Finance.apiPrefix(cleaned, maxUTF16: 200)
        if cleaned != text { draft.description = cleaned }
        if hadBreak { descriptionFocused = false }
    }

    private func paste(_ text: String) {
        if let value = Finance.parseKyat(text) {
            draft.amount = String(value)
        } else {
            amountRejected = true
            rejectionCount += 1
        }
    }

    private func cancel() {
        descriptionFocused = false
        if hasUnsaved { showCancel = true } else { close() }
    }

    private func close() {
        if let close = flow.close { close() } else { dismiss() }
    }

    private func save() async {
        guard !saving else { return }
        descriptionFocused = false
        saving = true
        defer { saving = false }
        error = nil
        do {
            try await draft.save(owner: owner, store: store, editing: editing, receiptBaseline: receiptBaseline)
            savedCount += 1
            close()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

#Preview {
    Text("Run the app with -demo -design-lab -ui-screen editor").ppText(.secondary).padding()
}
