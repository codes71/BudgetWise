import SwiftUI
import PocketPeekCore

private struct EntryDraft: Codable {
    var clientID: String? = UUID().uuidString.lowercased()
    var type: TransactionType = .expense
    var amount = ""
    var category = "Other"
    var description = ""
    var date = Finance.date()
    var items: [EntryItem] = []
}
struct TransactionEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    var transaction: TransactionDTO?
    var initialType: TransactionType = .expense
    var isModal = false
    @State private var draft = EntryDraft()
    @State private var owner = ""
    @State private var saving = false
    @State private var receiptBaseline: [TransactionDTO] = []
    @State private var error: String?
    @State private var loaded = false
    @State private var showDelete = false
    @State private var showDiscard = false
    @State private var calendarOpen = false
    @State private var restoredDraft = false
    @State private var pastExpenses: [TransactionDTO] = []
    private enum Field: Hashable { case amount, description }
    @FocusState private var focus: Field?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if restoredDraft {
                    NoticeView(message: store.text("Draft restored. Continue where you left off.", "မူကြမ်း ပြန်ဖွင့်ထားပါသည်။ ရပ်ထားသည့်နေရာမှ ဆက်ရေးနိုင်ပါသည်။"))
                }
                ManualChoices {
                    typeButton(.expense, name: store.text("Expense", "အသုံးစရိတ်"))
                    typeButton(.income, name: store.text("Income", "ဝင်ငွေ"))
                }
                PeekCard { amountField }
                VStack(alignment: .leading, spacing: 6) {
                    fieldTitle(store.text("Description", "အကြောင်းအရာ"))
                    TextField(store.text("What was it for?", "ဘာအတွက်လဲ"), text: $draft.description, axis: .vertical)
                        .focused($focus, equals: .description)
                        .submitLabel(.done)
                        .onSubmit { focus = nil }
                        .accessibilityLabel(store.text("Description", "အကြောင်းအရာ"))
                        .accessibilityIdentifier("entry-description")
                        .padding(.horizontal, 13).padding(.vertical, 9)
                        .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                        .background(PeekTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(PeekTheme.line) }
                }
                if draft.type == .expense {
                    recentChoices
                    categoryChoices
                } else {
                    incomeChoices
                }
                dateChoices
                if let transaction { Text(sourceLabel(transaction.source)).font(.footnote).foregroundStyle(PeekTheme.muted) }
                if !draft.items.isEmpty {
                    PeekCard {
                        fieldTitle(store.text("Receipt items", "ပြေစာပစ္စည်းများ"))
                        ItemFields(items: $draft.items)
                    }
                }
                if let transcript = transaction?.transcript {
                    PeekCard {
                        fieldTitle(store.text("Transcript", "အသံမှတ်တမ်းစာသား"))
                        Text(transcript)
                    }
                }
                if let error { NoticeView(message: error) }
                if let transaction, let failure = store.snapshot?.transactions.first(where: { $0.id == transaction.clientId })?.failureMessage {
                    NoticeView(message: failure)
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            .frame(maxWidth: 620).frame(maxWidth: .infinity)
        }
        .background(PeekTheme.ground)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button { Task { await save() } } label: {
                if saving { ProgressView() }
                else { Text(transaction != nil ? store.text("Save changes", "အပြောင်းအလဲများသိမ်းမည်") : store.text("Save entry", "သိမ်းမည်")) }
            }
            .buttonStyle(PeekButtonStyle())
            .disabled(saving || owner.isEmpty || Finance.parseKyat(draft.amount) == nil || draft.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityIdentifier("entry-save")
            .padding(.horizontal, 20).padding(.vertical, 10)
            .frame(maxWidth: 620).frame(maxWidth: .infinity).background(PeekTheme.ground)
        }
        .navigationTitle(transaction != nil ? store.text("Edit entry", "စာရင်းပြင်မည်") : draft.type == .income ? store.text("Add income", "ဝင်ငွေထည့်မည်") : store.text("Type an entry", "ရိုက်ထည့်မည်"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                if focus != nil {
                    Spacer()
                    Button(store.text("Done", "ပြီးပါပြီ")) { focus = nil }
                }
            }
            if isModal {
                ToolbarItem(placement: .cancellationAction) { Button(store.text("Cancel", "မလုပ်တော့ပါ")) { dismiss() } }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if transaction == nil {
                        Button(store.text("Discard draft", "မူကြမ်းဖျက်မည်"), systemImage: "trash", role: .destructive) { showDiscard = true }
                    } else {
                        Button(store.text("Delete entry", "စာရင်းဖျက်မည်"), systemImage: "trash", role: .destructive) { showDelete = true }
                    }
                } label: { Label(store.text("Entry options", "စာရင်း ရွေးချယ်ရန်"), systemImage: "ellipsis") }
            }
        }
        .disabled(saving)
        .interactiveDismissDisabled(saving)
        .navigationBarBackButtonHidden(saving)
        .task {
            guard !loaded else { return }
            load()

        }
        .sheet(isPresented: $calendarOpen) {
            NavigationStack {
                ScrollView {
                    DatePicker(store.text("Date", "ရက်စွဲ"), selection: dateBinding, in: ...Date(), displayedComponents: .date)
                        .datePickerStyle(.graphical).padding()
                }
                .navigationTitle(store.text("Choose date", "ရက်စွဲရွေးပါ"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(store.text("Done", "ပြီးပါပြီ")) { calendarOpen = false }
                    }
                }
            }
            .presentationDetents([.large]).presentationDragIndicator(.visible)
            .presentationBackground(PeekTheme.ground)
        }
        .onChange(of: draft.type) { _, _ in persist() }.onChange(of: draft.amount) { _, _ in persist() }.onChange(of: draft.description) { _, _ in persist() }.onChange(of: draft.category) { _, _ in persist() }.onChange(of: draft.date) { _, _ in persist() }.onChange(of: draft.items) { before, after in updateItemTotal(before: before, after: after); persist() }
        .confirmationDialog(store.text("Delete this entry?", "ဒီစာရင်းကို ဖျက်မလား"), isPresented: $showDelete, titleVisibility: .visible) { Button(store.text("Delete", "ဖျက်မည်"), role: .destructive) { if let transaction { Task { await store.delete([transaction], owner: owner); dismiss() } } } }
        .confirmationDialog(store.text("Discard this draft?", "ဒီမူကြမ်းကို ဖျက်မလား"), isPresented: $showDiscard, titleVisibility: .visible) { Button(store.text("Discard", "ဖျက်မည်"), role: .destructive) { if transaction == nil { store.clearDraft(owner: owner, key: draftKey(draft.type)) }; dismiss() } }
    }
    private var formattedAmount: String {
        guard !draft.amount.isEmpty,
              draft.amount.allSatisfy({ $0.isWholeNumber || $0 == "," }),
              let value = Finance.parseKyat(draft.amount, allowZero: true) else { return draft.amount }
        return String(store.money(value).dropLast(3))
    }

    private func fieldTitle(_ title: String) -> some View {
        Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(PeekTheme.muted)
            .accessibilityAddTraits(.isHeader)
    }

    private func choice(_ title: String, selected: Bool = false, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(ManualChipStyle(selected: selected))
            .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func typeButton(_ type: TransactionType, name: String) -> some View {
        choice(name, selected: draft.type == type) {
            guard draft.type != type else { return }
            focus = nil
            if transaction == nil {
                guard store.saveDraft(draft, owner: owner, key: draftKey(draft.type)) else { return }
                draft = newDraft(type: type)
            } else {
                draft.type = type
            }
        }
    }

    private var recentMatches: [TransactionDTO] {
        let query = draft.description.trimmingCharacters(in: .whitespacesAndNewlines)
        let amount = Finance.parseKyat(draft.amount)
        return Array(pastExpenses.lazy.filter { entry in
            (query.isEmpty || entry.description.localizedCaseInsensitiveContains(query))
                && !(entry.description.caseInsensitiveCompare(query) == .orderedSame && entry.amountKyat == amount)
        }.prefix(3))
    }

    @ViewBuilder private var recentChoices: some View {
        let matches = recentMatches
        if !matches.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                fieldTitle(store.text("Recent entries", "လတ်တလော စာရင်းများ"))
                ManualChoices {
                    ForEach(matches) { row in
                        choice(row.description) {
                            draft.description = row.description
                            draft.amount = String(row.amountKyat)
                            draft.category = row.category
                            focus = nil
                        }
                        .accessibilityHint(store.money(row.amountKyat) + " · " + store.categoryTitle(row.category))
                    }
                }
            }
        }
    }

    private var categoryChoices: some View {
        let categories = store.categories
        let preferred = ["Food and Drink Item", "Transport"].filter(categories.contains)
        var quick = Array((preferred + categories.filter { !preferred.contains($0) }).prefix(2))
        if !quick.contains(draft.category) { quick.append(draft.category) }
        return VStack(alignment: .leading, spacing: 6) {
            fieldTitle(store.text("Category", "အမျိုးအစား"))
            ManualChoices {
                ForEach(quick, id: \.self) { category in
                    choice(store.categoryTitle(category), selected: draft.category == category) { draft.category = category }
                }
                Menu {
                    Picker(store.text("Category", "အမျိုးအစား"), selection: $draft.category) {
                        ForEach(Array(Set(categories + [draft.category])).sorted(), id: \.self) { category in
                            Text(store.categoryTitle(category)).tag(category)
                        }
                    }
                } label: { Text(store.text("More…", "နောက်ထပ်…")) }
                .buttonStyle(ManualChipStyle(selected: false))
                .accessibilityLabel(store.text("More categories", "နောက်ထပ် အမျိုးအစားများ"))
            }
        }
    }

    private var incomeChoices: some View {
        VStack(alignment: .leading, spacing: 6) {
            fieldTitle(store.text("Income source", "ဝင်ငွေရရှိရာ"))
            ManualChoices {
                ForEach([store.text("Salary", "လစာ"), store.text("Shop income", "ဆိုင်ဝင်ငွေ"), store.text("Family support", "မိသားစုထောက်ပံ့ငွေ"), store.text("Other income", "အခြားဝင်ငွေ")], id: \.self) { source in
                    choice(source, selected: draft.description == source) { draft.description = source }
                }
            }
        }
    }

    private var dateChoices: some View {
        let today = Finance.date()
        let yesterday = Finance.date((parseDate(today) ?? Date()).addingTimeInterval(-86_400))
        let otherDay = draft.date != today && draft.date != yesterday
        return VStack(alignment: .leading, spacing: 6) {
            fieldTitle(store.text("Date", "ရက်စွဲ"))
            ManualChoices {
                choice(store.text("Today", "ဒီနေ့"), selected: draft.date == today) { draft.date = today }
                choice(store.text("Yesterday", "မနေ့က"), selected: draft.date == yesterday) { draft.date = yesterday }
                choice(otherDay ? receiptDisplayDate(draft.date, locale: store.displayLocale) : store.text("Calendar", "ပြက္ခဒိန်"), selected: otherDay) {
                    focus = nil
                    calendarOpen = true
                }
            }
        }
    }

    private var amountField: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(store.text("Amount", "ပမာဏ")).font(.subheadline.weight(.semibold)).foregroundStyle(PeekTheme.muted)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                let value = focus == .amount ? draft.amount : formattedAmount
                let zero = store.myanmarDigits ? "၀" : "0"
                Text(value.isEmpty ? zero : value)
                    .font(amountFont).lineLimit(1).padding(.trailing, 5)
                    .hidden().accessibilityHidden(true)
                    .overlay(alignment: .leading) { amountInput }
                    .frame(minHeight: 44)
                Text(store.text("Ks", "ကျပ်")).font(.headline).foregroundStyle(PeekTheme.muted)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle()).onTapGesture { focus = .amount }
            if !draft.amount.isEmpty, Finance.parseKyat(draft.amount) == nil {
                Label(store.text("Enter a whole kyat amount greater than zero.", "သုညထက် ပိုသော ကျပ်ငွေပမာဏ အပြည့်ကို ထည့်ပါ။"),
                      systemImage: "exclamationmark.circle")
                    .font(.footnote).foregroundStyle(PeekTheme.coralText)
            }
        }
    }

    private var amountFont: Font {
        if store.myanmarDigits { return .custom("Padauk-Bold", size: 46, relativeTo: .largeTitle) }
        return store.ledgerFont(size: 46, weight: .bold, relativeTo: .largeTitle)
    }

    private var amountInput: some View {
        TextField(store.text("Amount in kyat", "ကျပ်ငွေပမာဏ"),
                          text: Binding(get: { focus == .amount ? draft.amount : formattedAmount }, set: { draft.amount = $0 }),
                          prompt: Text(store.myanmarDigits ? "၀" : "0").foregroundStyle(PeekTheme.muted))
            .font(amountFont).foregroundStyle(PeekTheme.ink)
            .keyboardType(.numberPad).focused($focus, equals: .amount)
            .submitLabel(.next).onSubmit { focus = .description }
            .accessibilityLabel(store.text("Amount in kyat", "ကျပ်ငွေပမာဏ")).accessibilityIdentifier("entry-amount")
    }

    private func sourceLabel(_ source: TransactionSource) -> String {
        switch source {
        case .voice: return store.text("Voice entry", "အသံဖြင့်ထည့်ထားသည်")
        case .scan: return store.text("Scanned entry", "ဓာတ်ပုံဖတ်ထားသည်")
        case .web: return store.text("Web entry", "ဝဘ်မှထည့်ထားသည်")
        case .manual: return store.text("Typed entry", "ရိုက်ထည့်ထားသည်")
        }
    }

    private var dateBinding: Binding<Date> {
        Binding(get: { parseDate(draft.date) ?? Date() }, set: { draft.date = Finance.date($0) })
    }
    private func load() {
        guard !loaded, let id = store.session?.user.id else { return }; owner = id; loaded = true
        if let transaction {
            if let receipt = transaction.receiptId { receiptBaseline = store.transactions.filter { $0.receiptId == receipt } }
            draft = EntryDraft(type: transaction.type, amount: String(transaction.amountKyat), category: transaction.category, description: transaction.description, date: transaction.date, items: transaction.items ?? [])
        } else {
            draft = newDraft(type: initialType)
            var seen = Set<String>()
            pastExpenses = store.transactions.filter { row in
                let key = row.description.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return row.type == .expense && !key.isEmpty && seen.insert(key).inserted
            }
        }
    }

    private func draftKey(_ type: TransactionType) -> String { "manual." + type.rawValue }

    private func newDraft(type: TransactionType) -> EntryDraft {
        restoredDraft = false
        let key = draftKey(type)
        var restored = store.loadDraft(EntryDraft.self, owner: owner, key: key)
        if restored == nil, let legacy = store.loadDraft(EntryDraft.self, owner: owner, key: "manual"),
           legacy.type == type, store.saveDraft(legacy, owner: owner, key: key) {
            restored = legacy
            store.clearDraft(owner: owner, key: "manual")
        }
        if var restored {
            if let savedID = restored.clientID, store.transactions.contains(where: { $0.clientId == savedID }) {
                store.clearDraft(owner: owner, key: key)
            } else {
                restoredDraft = !restored.amount.isEmpty || !restored.description.isEmpty || !restored.items.isEmpty || restored.date != Finance.date()
                if restored.clientID == nil { restored.clientID = UUID().uuidString.lowercased() }
                return restored
            }
        }
        let category = store.categories.contains("Food and Drink Item") ? "Food and Drink Item" : store.categories.first ?? "Other"
        return EntryDraft(type: type, category: category)
    }

    private func persist() {
        guard loaded, transaction == nil else { return }
        store.saveDraft(draft, owner: owner, key: draftKey(draft.type))
    }

    private func updateItemTotal(before: [EntryItem], after: [EntryItem]) {
        guard loaded, !before.isEmpty, let previousAmount = Finance.parseKyat(draft.amount) else { return }
        func total(_ items: [EntryItem]) -> Int64? {
            var result: Int64 = 0
            for item in items {
                guard (1...999).contains(item.quantity), item.unitPrice >= 0 else { return nil }
                let line = Int64(item.quantity).multipliedReportingOverflow(by: item.unitPrice)
                guard !line.overflow else { return nil }
                let sum = result.addingReportingOverflow(line.partialValue)
                guard !sum.overflow, sum.partialValue <= Finance.maxKyat else { return nil }; result = sum.partialValue
            }
            return result
        }
        guard let oldTotal = total(before), let newTotal = total(after) else { return }
        let adjusted = previousAmount.addingReportingOverflow(newTotal - oldTotal)
        if !adjusted.overflow, adjusted.partialValue > 0, adjusted.partialValue <= Finance.maxKyat { draft.amount = String(adjusted.partialValue) }
    }
    private func save() async {
        guard !saving else { return }
        saving = true; defer { saving = false }; error = nil
        do {
            guard let amount = Finance.parseKyat(draft.amount), Finance.validDate(draft.date), draft.date <= Finance.date() else { throw ValidationError.invalidAmount }
            if let original = transaction {
                guard let current = store.transactions.first(where: { $0.clientId == original.clientId }), current == original else { throw ValidationError.entryGone }
            }
            if transaction == nil, !store.saveDraft(draft, owner: owner, key: draftKey(draft.type)) { throw APIError.invalidResponse }
            var input = TransactionInput(clientId: transaction?.source == .scan && transaction?.receiptId == nil ? transaction!.clientId : draft.clientID ?? UUID().uuidString.lowercased(), type: draft.type, amount: amount, category: draft.type == .income ? "Income" : draft.category, description: draft.description.trimmingCharacters(in: .whitespacesAndNewlines), date: draft.date, source: transaction?.source == .web ? .manual : transaction?.source ?? .manual, transcript: transaction?.transcript, receiptId: draft.type == .income ? nil : transaction?.receiptId, merchant: draft.type == .income ? nil : transaction?.merchant, items: draft.type == .income || draft.items.isEmpty ? nil : draft.items)
            if transaction == nil { input.source = .manual }
            try Finance.validate(input)
            var inputs = [input]
            var replaced = transaction.map { [$0.clientId] } ?? []
            if let original = transaction, original.receiptId != nil, draft.type == .expense, draft.date != original.date {
                for sibling in receiptBaseline where sibling.clientId != original.clientId {
                    inputs.append(TransactionInput(clientId: UUID().uuidString.lowercased(), type: sibling.type, amount: sibling.amountKyat, category: sibling.category, description: sibling.description, date: draft.date, source: sibling.source == .web ? .manual : sibling.source, transcript: sibling.transcript, receiptId: sibling.receiptId, merchant: sibling.merchant, items: sibling.items))
                    replaced.append(sibling.clientId)
                }
            }
            try await store.save(inputs, owner: owner, replacing: replaced, expected: transaction.map { receiptBaseline.isEmpty ? [$0] : receiptBaseline })
            if transaction == nil { store.clearDraft(owner: owner, key: draftKey(draft.type)) }; dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
private struct ManualChoices<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { content }.fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading, spacing: 6) { content }
        }
    }
}

private struct ManualChipStyle: ButtonStyle {
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.subheadline.weight(selected ? .bold : .medium))
            .foregroundStyle(selected ? Color.white : PeekTheme.ink)
            .padding(.horizontal, 12).frame(minHeight: 44)
            .background(selected ? PeekTheme.forest : PeekTheme.raised, in: Capsule())
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

struct ItemFields: View {
    @EnvironmentObject private var store: AppStore
    @Binding var items: [EntryItem]
    var onMove: ((Int, String) -> Void)? = nil
    var body: some View {
        ForEach(Array(items.enumerated()), id: \.offset) { index, item in
            let binding = Binding<EntryItem>(
                get: { items.indices.contains(index) ? items[index] : item },
                set: { replacement in if items.indices.contains(index) { items[index] = replacement } })
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 14) {
                    TextField(store.text("Item name", "ပစ္စည်းအမည်"), text: binding.name)
                        .textFieldStyle(.roundedBorder)
                    HStack {
                        Text(store.text("Quantity", "အရေအတွက်"))
                        Spacer()
                        TextField(store.text("Quantity", "အရေအတွက်"), value: binding.quantity, format: .number)
                            .multilineTextAlignment(.trailing).keyboardType(.numberPad).frame(minWidth: 42)
                        Stepper(store.text("Adjust quantity", "အရေအတွက်ပြောင်းမည်"), value: binding.quantity, in: 1...999)
                            .labelsHidden().fixedSize()
                    }
                    LabeledContent(store.text("Unit price (Ks)", "တစ်ခုဈေး (ကျပ်)")) {
                        TextField(store.text("Unit price (Ks)", "တစ်ခုဈေး (ကျပ်)"), value: binding.unitPrice, format: .number)
                            .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    }
                    if let onMove {
                        Menu {
                            ForEach(store.categories, id: \.self) { category in
                                Button(store.categoryTitle(category)) { if items.indices.contains(index) { onMove(index, category) } }
                            }
                        } label: { Label(store.text("Move to category", "အမျိုးအစား ပြောင်းမည်"), systemImage: "folder") }
                    }
                    Button(role: .destructive) {
                        if items.indices.contains(index) { items.remove(at: index) }
                    } label: { Label(store.text("Remove item", "ပစ္စည်းဖယ်မည်"), systemImage: "minus.circle") }
                }
                .padding(.vertical, 8).buttonStyle(.borderless)
            } label: {
                LabeledContent {
                    Text(store.money(item.amount)).font(.subheadline.weight(.semibold)).monospacedDigit()
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.name.isEmpty ? store.text("New item", "ပစ္စည်းအသစ်") : item.name)
                        Text(item.quantity.formatted(.number.locale(store.displayLocale)) + " × " + store.money(item.unitPrice))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
        }
        Button { items.append(EntryItem(name: "", unitPrice: 0)) } label: {
            Label(store.text("Add item", "ပစ္စည်းထည့်မည်"), systemImage: "plus.circle")
        }.buttonStyle(.borderless)
    }
}
func parseDate(_ value: String) -> Date? {
    let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.timeZone = TimeZone(identifier: "Asia/Yangon"); formatter.dateFormat = "yyyy-MM-dd"; return formatter.date(from: value)
}
struct ReceiptDetailView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let receiptID: String
    private var rows: [TransactionDTO] { store.transactions.filter { $0.receiptId == receiptID } }
    @State private var delete = false
    @State private var editReceipt: ReceiptEditRoute?
    @State private var owner = ""
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if rows.isEmpty {
                    ContentUnavailableView(store.text("Receipt unavailable", "ပြေစာ မရှိပါ"), systemImage: "receipt")
                } else {
                    Text(rows.first?.merchant ?? store.text("Receipt", "ပြေစာ")).font(store.journalFont(.largeTitle, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                    ReceiptHeader(title: store.text("Receipt total", "ပြေစာစုစုပေါင်း"), date: rows.first?.date,
                                  amount: store.money(store.amount(rows, type: .expense)), amountLabel: store.text("Receipt total", "ပြေစာစုစုပေါင်း"))
                    ForEach(rows) { row in
                        NavigationLink { TransactionEditor(transaction: row) } label: {
                            HStack(spacing: 12) {
                                PeekCategoryBadge(category: row.category)
                                CaptureAmountRow(title: store.categoryTitle(row.category), detail: row.description,
                                                 amount: store.money(row.amountKyat))
                            }
                        }.buttonStyle(.plain)
                        ForEach(Array((row.items ?? []).enumerated()), id: \.offset) { _, item in
                            CaptureAmountRow(title: item.name,
                                             detail: item.quantity.formatted(.number.locale(store.displayLocale)) + " × " + store.money(item.unitPrice),
                                             amount: store.money(item.amount))
                                .padding(.leading, 12)
                        }
                        Divider()
                    }
                }
            }.frame(maxWidth: 580, alignment: .leading).padding(20).frame(maxWidth: .infinity)
        }
        .background(PeekTheme.ground)
        .safeAreaInset(edge: .bottom) {
            CaptureActionBar {
                Button(store.text("Edit receipt", "ပြေစာ ပြင်မည်")) { editReceipt = ReceiptEditRoute(rows: rows, owner: owner) }
                    .buttonStyle(PeekButtonStyle()).disabled(rows.isEmpty || owner.isEmpty)
            }
        }
        .navigationTitle(store.text("Receipt", "ပြေစာ")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button(store.text("Delete receipt", "ပြေစာဖျက်မည်"), role: .destructive) { delete = true }
                } label: { Label(store.text("Receipt options", "ပြေစာ ရွေးချယ်ရန်"), systemImage: "ellipsis") }
                .disabled(rows.isEmpty || owner.isEmpty)
            }
        }
        .task { if owner.isEmpty { owner = store.session?.user.id ?? "" } }
        .sheet(item: $editReceipt) { route in
            NavigationStack {
                let entries = route.rows.map { row in DraftEntry(type: row.type, amount: row.amount, category: row.category, description: row.description, date: row.date, clientId: row.clientId, items: row.items?.map { ScanItem(name: $0.name, amount: $0.amount, quantity: $0.quantity, unitPrice: $0.unitPrice) }) }
                let result = ScanResult(kind: "receipt", merchant: route.rows.first?.merchant, date: route.rows.first?.date, total: Double(store.amount(route.rows, type: .expense)), entries: entries)
                DraftReviewView(entries: entries, source: .scan, owner: route.owner, receipt: result, existingReceipt: route.rows, onSaved: { editReceipt = nil })
            }
        }
        .confirmationDialog(store.text("Delete all entries from this receipt?", "ဒီပြေစာထဲက စာရင်းအားလုံး ဖျက်မလား"), isPresented: $delete, titleVisibility: .visible) { Button(store.text("Delete receipt", "ပြေစာဖျက်မည်"), role: .destructive) { Task { await store.delete(rows, owner: owner); dismiss() } } }
    }
}

func receiptDisplayDate(_ value: String, locale: Locale) -> String {
    guard let date = parseDate(value) else { return value }
    let style = Date.FormatStyle(
        date: .abbreviated,
        time: .omitted,
        locale: locale,
        timeZone: TimeZone(identifier: "Asia/Yangon") ?? .current
    )
    return date.formatted(style)
}

struct ReceiptHeader: View {
    @EnvironmentObject private var store: AppStore
    let title: String
    let date: String?
    let amount: String?
    let amountLabel: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                Image("PocketReceipt").resizable().scaledToFit().frame(width: 25, height: 25)
                    .accessibilityHidden(true)
                Spacer()
                if let date {
                    Text(receiptDisplayDate(date, locale: store.displayLocale))
                        .font(.subheadline.weight(.medium))
                }
            }
            Text(title).font(store.journalFont(.headline, weight: .semibold))
            if let amount {
                let parts = amount.split(separator: " ")
                ViewThatFits(in: .horizontal) {
                    Text(amount).fixedSize()
                    VStack(alignment: .leading, spacing: 2) {
                        Text(parts.first.map(String.init) ?? amount).lineLimit(1).minimumScaleFactor(0.5)
                        if parts.count > 1 { Text(parts.dropFirst().joined(separator: " ")).font(.title3) }
                    }
                }
                .font(store.journalFont(.largeTitle, weight: .bold)).monospacedDigit()
                .accessibilityElement(children: .ignore).accessibilityLabel(amountLabel + ", " + amount)
            }
        }
        .padding(20).foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PeekTheme.forest, in: RoundedRectangle(cornerRadius: 18))
    }
}

private struct ReceiptEditRoute: Identifiable { let id = UUID(); let rows: [TransactionDTO]; let owner: String }
