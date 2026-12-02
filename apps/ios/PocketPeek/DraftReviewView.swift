import SwiftUI
import PocketPeekCore

private struct ReviewEntry: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var clientID: String?
    var selected = true
    var type: TransactionType
    var amount: String
    var category: String
    var description: String
    var date: String
    var guessed: Bool
    var items: [EntryItem]
    var duplicate = false
    init(_ entry: DraftEntry, duplicate: Bool = false) {
        clientID = entry.clientId ?? UUID().uuidString.lowercased(); type = entry.type; amount = String(Finance.roundedKyat(entry.amount) ?? 0)
        category = entry.category; description = entry.description; date = entry.date; guessed = entry.dateGuessed ?? false
        items = entry.items?.map { EntryItem(name: $0.name, quantity: $0.quantity ?? 1, unitPrice: $0.unitPrice ?? $0.amount) } ?? []
        self.duplicate = duplicate; selected = !duplicate
    }
}
private struct ReceiptSourcePhoto: View {
    let data: Data
    let title: String
    @State private var expanded = false
    @State private var photo: UIImage?

    var body: some View {
        DisclosureGroup(title, isExpanded: $expanded) {
            if let photo {
                Image(uiImage: photo).resizable().scaledToFit().frame(maxHeight: 480).accessibilityLabel(title)
            }
        }
        .task(id: expanded) {
            photo = expanded ? UIImage(data: data) : nil
        }
    }
}

private struct ReviewState: Codable { var signature: String; var entries: [ReviewEntry]; var receiptID: String; var combinedID: String?; var editedTranscript: String? }
struct DraftReviewView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let source: TransactionSource
    let owner: String
    let transcript: String?
    let receipt: ScanResult?
    let image: Data?
    let onSaved: (() -> Void)?
    let existingReceipt: [TransactionDTO]
    private let original: [DraftEntry]
    @State private var editedTranscript: String
    @State private var entries: [ReviewEntry]
    @State private var receiptID = UUID().uuidString.lowercased()
    @State private var combinedID = UUID().uuidString.lowercased()
    @State private var saving = false
    @State private var error: String?
    @State private var acceptMismatch = false
    @State private var combine = false
    @State private var combinedCategory = "Other"
    @State private var loaded = false
    @State private var saved = false
    init(entries: [DraftEntry], source: TransactionSource, owner: String, transcript: String? = nil, receipt: ScanResult? = nil, image: Data? = nil, existingReceipt: [TransactionDTO] = [], onSaved: (() -> Void)? = nil) {
        original = entries; self.source = source; self.owner = owner; self.transcript = transcript; self.receipt = receipt; self.image = image; self.onSaved = onSaved; self.existingReceipt = existingReceipt
        _editedTranscript = State(initialValue: transcript ?? "")
        _receiptID = State(initialValue: existingReceipt.first?.receiptId ?? UUID().uuidString.lowercased())
        _entries = State(initialValue: entries.map { entry in
            var reviewed = ReviewEntry(entry)
            if !existingReceipt.isEmpty { reviewed.clientID = UUID().uuidString.lowercased() }
            return reviewed
        })
    }
    private var selected: [ReviewEntry] { entries.filter(\.selected) }
    private var sum: Int64? {
        var result: Int64 = 0
        for row in selected { guard let amount = Finance.parseKyat(row.amount) else { return nil }; let next = result.addingReportingOverflow(amount); guard !next.overflow, next.partialValue <= Finance.maxKyat else { return nil }; result = next.partialValue }
        return result
    }
    private var target: Int64? { receipt?.total.flatMap(Finance.roundedKyat) }
    private var mismatch: Bool { receipt?.kind == "receipt" && target != nil && sum != target }
    private var signature: String { source.rawValue + (receipt?.merchant ?? "") + original.map { $0.id }.joined(separator: "|") + existingReceipt.map { $0.updatedAt }.joined(separator: "|") }
    private var headerAmount: Int64? {
        if !existingReceipt.isEmpty { return sum }
        if receipt?.kind == "history" { return nil }
        if receipt?.kind == "payment" { return sum }
        return target
    }

    private var reviewTitle: String {
        if !existingReceipt.isEmpty { return store.text("Change items", "ပစ္စည်းများ ပြင်မည်") }
        switch receipt?.kind {
        case "receipt": return store.text("Check receipt", "ပြေစာစစ်ဆေးမည်")
        case "history": return store.text("Check payments", "ငွေပေးချေမှုများ စစ်ဆေးမည်")
        case .some: return store.text("Check payment", "ငွေပေးချေမှု စစ်ဆေးမည်")
        case nil: return store.text("Review entries", "စာရင်းစစ်ဆေးမည်")
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                Text(saved ? store.text("Entries saved", "စာရင်းသိမ်းပြီးပါပြီ") : reviewTitle)
                    .font(store.journalFont(.largeTitle, weight: .bold)).accessibilityAddTraits(.isHeader)
                if saved {
                    Image(systemName: "checkmark.circle.fill").font(.largeTitle)
                        .foregroundStyle(PeekTheme.accent).accessibilityHidden(true)
                    ForEach(selected) { row in
                        CaptureAmountRow(title: row.description,
                                         detail: store.categoryTitle(row.category),
                                         amount: Finance.parseKyat(row.amount).map(store.money) ?? row.amount)
                    }
                } else {
                    if let receipt {
                        ReceiptHeader(
                            title: receipt.merchant ?? (receipt.kind == "receipt" ? store.text("Receipt", "ပြေစာ") : "KPay"),
                            date: receipt.date, amount: headerAmount.map(store.money),
                            amountLabel: receipt.kind == "payment" ? store.text("Payment", "ငွေပေးချေမှု") : store.text("Receipt total", "ပြေစာစုစုပေါင်း")
                        )
                        if existingReceipt.isEmpty, receipt.kind == "receipt", let merchant = receipt.merchant,
                           store.transactions.contains(where: { $0.merchant == merchant && $0.date == receipt.date && $0.receiptId != nil }) {
                            NoticeView(message: store.text("A receipt from this merchant and date is already in your ledger. Check for duplicates.", "ဒီဆိုင်နဲ့ ဒီရက်စွဲက ပြေစာတစ်ခု ရှိပြီးသားဖြစ်နိုင်လို့ ထပ်နေသလား စစ်ပါ။"))
                        }
                    }
                    if transcript != nil {
                        VoiceWaveformCard(levels: nil, height: 76)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(store.text("Your words", "သင့်စာသား")).font(.subheadline).foregroundStyle(PeekTheme.muted)
                            TextField(store.text("Your words", "သင့်စာသား"), text: $editedTranscript, axis: .vertical)
                                .font(store.journalFont(.title3, weight: .semibold)).lineLimit(2...8)
                                .accessibilityIdentifier("voice-heard")
                        }
                        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
                        .background(PeekTheme.wash, in: RoundedRectangle(cornerRadius: 17))
                    }
                    if mismatch { reconciliation }
                    Text(store.text("Entries", "စာရင်းများ")).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    ForEach($entries) { $entry in
                        if source == .voice {
                            entryFields($entry)
                        } else {
                            entryRow($entry)
                        }
                        Divider()
                    }
                    if receipt?.kind == "receipt" { groupingOptions }
                    if let image {
                        ReceiptSourcePhoto(data: image, title: store.text("Original photo", "မူရင်းဓာတ်ပုံ"))
                    }
                    if let error { NoticeView(message: error) }
                }
            }
            .frame(maxWidth: 580, alignment: .leading).padding(20).frame(maxWidth: .infinity)
        }
        .background(PeekTheme.ground)
        .safeAreaInset(edge: .bottom) {
            if saved {
                CaptureActionBar { Button(store.text("Done", "ပြီးပါပြီ")) { dismiss() }.buttonStyle(PeekButtonStyle()) }
            } else { saveBar }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(source == .voice ? store.text("Voice entry", "အသံဖြင့်စာရင်းထည့်မည်") : store.text("Receipt", "ပြေစာ"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !existingReceipt.isEmpty {
                ToolbarItem(placement: .cancellationAction) { Button(store.text("Cancel", "မလုပ်တော့ပါ")) { dismiss() }.disabled(saving) }
            }
        }
        .disabled(saving)
        .interactiveDismissDisabled(saving)
        .navigationBarBackButtonHidden(saving)
        .task {
            guard !loaded else { return }; loaded = true
            if let restored = store.loadDraft(ReviewState.self, owner: owner, key: source.rawValue + "-review"), restored.signature == signature { entries = restored.entries; receiptID = restored.receiptID; combinedID = restored.combinedID ?? combinedID; editedTranscript = restored.editedTranscript ?? editedTranscript }
            let editingIDs = Set(existingReceipt.map(\.clientId))
            let existing = Set(store.transactions.map(\.clientId)).subtracting(editingIDs)
            for index in entries.indices {
                if entries[index].clientID == nil { entries[index].clientID = UUID().uuidString.lowercased() }
                if let id = entries[index].clientID, existing.contains(id) { entries[index].duplicate = true; entries[index].selected = false }
            }
            if existingReceipt.isEmpty, receipt?.kind == "receipt", store.transactions.contains(where: { $0.receiptId == receiptID }) { saved = true; onSaved?() }
            else { persist() }
        }
        .onChange(of: entries) { _, _ in persist() }
        .onChange(of: editedTranscript) { _, _ in persist() }
    }
    @ViewBuilder private func entryRow(_ binding: Binding<ReviewEntry>) -> some View {
        let row = binding.wrappedValue
        let title = receipt?.kind == "receipt" ? store.categoryTitle(row.category) : row.description
        let detail = row.duplicate ? store.text("Already saved", "သိမ်းပြီးသား") :
            !row.selected ? store.text("Excluded", "မထည့်ပါ") :
            row.guessed ? store.text("Check the date", "ရက်စွဲစစ်ပါ") :
            receipt?.kind == "receipt" ? store.categoryTitle(row.category) : store.categoryTitle(row.category) + " · " + receiptDisplayDate(row.date, locale: store.displayLocale)
        HStack(spacing: 10) {
            if receipt?.kind == "history" {
                Button { binding.selected.wrappedValue.toggle() } label: {
                    Image(systemName: row.selected || row.duplicate ? "checkmark.circle.fill" : "circle")
                        .font(.title2).foregroundStyle(row.duplicate ? PeekTheme.muted : PeekTheme.accent)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .disabled(row.duplicate)
                .accessibilityLabel(store.text("Include payment", "ငွေပေးချေမှု ထည့်မည်") + " " + row.description)
                .accessibilityValue(row.selected ? store.text("Included", "ထည့်ထားသည်") : detail)
            } else { PeekCategoryBadge(category: row.category) }
            NavigationLink { editDetails(binding) } label: {
                CaptureAmountRow(title: title, detail: detail, amount: Finance.parseKyat(row.amount, allowZero: true).map(store.money) ?? row.amount)
            }
            .buttonStyle(.plain)
        }
        if row.selected, !row.items.isEmpty || receipt?.kind == "receipt" {
            DisclosureGroup(store.text("Receipt items", "ပြေစာပစ္စည်းများ") + " (\(row.items.count.formatted(.number.locale(store.displayLocale))))") {
                ItemFields(items: itemBinding(for: row.id), onMove: { itemIndex, category in
                    if let index = entries.firstIndex(where: { $0.id == row.id }) { moveItem(from: index, item: itemIndex, to: category) }
                })
            }
        }
    }

    private func editDetails(_ binding: Binding<ReviewEntry>) -> some View {
        Form { entryFields(binding) }
        .scrollContentBackground(.hidden).background(PeekTheme.ground)
        .navigationTitle(store.text("Edit details", "အသေးစိတ်ပြင်မည်")).navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private func entryFields(_ binding: Binding<ReviewEntry>) -> some View {
        let row = binding.wrappedValue
        if source != .voice || entries.count > 1 || !row.selected {
            Toggle(store.text("Include entry", "ဒီစာရင်းထည့်မည်"), isOn: binding.selected).disabled(row.duplicate)
        }
        if row.selected {
            Picker(store.text("Type", "အမျိုးအစား"), selection: binding.type) {
                Text(store.text("Expense", "အသုံးစရိတ်")).tag(TransactionType.expense)
                Text(store.text("Income", "ဝင်ငွေ")).tag(TransactionType.income)
            }.pickerStyle(.segmented)
            LabeledContent(store.text("Amount (Ks)", "ပမာဏ (ကျပ်)")) {
                TextField(store.text("Amount (Ks)", "ပမာဏ (ကျပ်)"), text: binding.amount)
                    .keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing)
                    .accessibilityIdentifier(source == .voice ? "voice-entry-amount" : "receipt-entry-amount")
            }
            TextField(store.text("Description", "အကြောင်းအရာ"), text: binding.description, axis: .vertical)
            if row.type == .expense {
                Picker(store.text("Category", "အမျိုးအစား"), selection: binding.category) {
                    ForEach(Array(Set(store.categories + [row.category])).sorted(), id: \.self) { Text(store.categoryTitle($0)).tag($0) }
                }
            }
            DatePicker(store.text("Date", "ရက်စွဲ"), selection: Binding(get: { parseDate(binding.wrappedValue.date) ?? Date() }, set: { date in
                if let index = entries.firstIndex(where: { $0.id == row.id }) { setDate(Finance.date(date), at: index) }
            }), in: ...Date(), displayedComponents: .date)
        }
    }

    private var groupingOptions: some View {
        NavigationLink {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text(store.text("Group receipt entries", "ပြေစာစာရင်းများ အုပ်စုဖွဲ့ရန်"))
                        .font(store.journalFont(.largeTitle, weight: .bold))
                    if let receipt {
                        ReceiptHeader(title: receipt.merchant ?? store.text("Receipt", "ပြေစာ"), date: receipt.date,
                                      amount: sum.map(store.money), amountLabel: store.text("Selected total", "ရွေးထားတဲ့ စုစုပေါင်း"))
                    }
                    Button(store.text("Merge entries in the same category", "တူညီတဲ့ အမျိုးအစားတွေ ပေါင်းမည်")) { mergeByCategory() }
                        .buttonStyle(CaptureSecondaryStyle())
                    Toggle(store.text("Save as one receipt", "ပြေစာတစ်ခုအဖြစ် ပေါင်းသိမ်းမည်"), isOn: $combine)
                    if combine {
                        Picker(store.text("Category", "အမျိုးအစား"), selection: $combinedCategory) {
                            ForEach(Array(Set(store.categories + [combinedCategory])).sorted(), id: \.self) { Text(store.categoryTitle($0)).tag($0) }
                        }.pickerStyle(.menu)
                    }
                }.frame(maxWidth: 580, alignment: .leading).padding(20).frame(maxWidth: .infinity)
            }
            .background(PeekTheme.ground).navigationTitle(store.text("Grouping options", "အုပ်စုဖွဲ့ရန်"))
        } label: {
            HStack {
                Text(store.text("Grouping options", "အုပ်စုဖွဲ့ရန်")).font(.headline)
                Spacer()
                Image(systemName: "chevron.right").accessibilityHidden(true)
            }.frame(minHeight: 48).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private var reconciliation: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(store.text("Totals differ", "စုစုပေါင်းငွေ ကွာနေသည်"), systemImage: "exclamationmark.circle.fill")
                .font(.headline).foregroundStyle(PeekTheme.coralText).accessibilityAddTraits(.isHeader)
            CaptureAmountRow(title: store.text("Selected total", "ရွေးထားတဲ့ စုစုပေါင်း"), detail: "",
                             amount: sum.map(store.money) ?? store.text("Check amounts", "ပမာဏစစ်ပါ"))
            if let target, let sum {
                CaptureAmountRow(title: store.text("Difference", "ကွာဟချက်"), detail: "", amount: store.money(abs(target - sum)))
                    .foregroundStyle(PeekTheme.coralText)
                if target > sum {
                    Button(store.text("Add missing amount as Other", "လိုတဲ့ပမာဏကို အခြားအဖြစ်ထည့်မည်")) {
                        entries.append(ReviewEntry(DraftEntry(type: .expense, amount: Double(target - sum), category: "Other",
                                                              description: receipt?.merchant ?? "Receipt adjustment", date: receipt?.date ?? Finance.date())))
                    }.buttonStyle(CaptureSecondaryStyle())
                }
                Toggle(store.text("Use my selected total", "ရွေးထားတဲ့စုစုပေါင်းကို သုံးမည်"), isOn: $acceptMismatch)
            }
        }.padding(16).background(PeekTheme.coral.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
    }

    private var saveBar: some View {
        let count = selected.count
        let addLabel = count == 1 || combine ? store.text("Save entry", "စာရင်းသိမ်းမည်") : store.text("Save \(count.formatted(.number.locale(store.displayLocale))) entries", "စာရင်း \(count.formatted(.number.locale(store.displayLocale))) ခု သိမ်းမည်")
        return VStack(spacing: 7) {
            if let sum {
                if receipt?.kind == "receipt", target == sum {
                    Label(store.text("Totals match", "စုစုပေါင်းတူသည်"), systemImage: "checkmark.circle")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(PeekTheme.accent)
                } else {
                    CaptureAmountRow(title: store.text("Selected total", "ရွေးထားတဲ့ စုစုပေါင်း"), detail: "", amount: store.money(sum))
                }
            }
            Button { Task { await save() } } label: {
                if saving { ProgressView() }
                else { Text(existingReceipt.isEmpty ? addLabel : store.text("Save changes", "အပြောင်းအလဲများသိမ်းမည်")) }
            }.buttonStyle(PeekButtonStyle())
                .accessibilityIdentifier(source == .voice ? "voice-save" : "receipt-save")
                .disabled(saving || count == 0 || sum == nil || (mismatch && !acceptMismatch))
        }.padding(.horizontal, 20).padding(.vertical, 10)
        .frame(maxWidth: 620).frame(maxWidth: .infinity).background(PeekTheme.ground)
        .overlay(alignment: .top) { Divider() }
    }

    private func setDate(_ date: String, at index: Int) {
        if receipt?.kind == "receipt" {
            for row in entries.indices { entries[row].date = date; entries[row].guessed = false }
        } else { entries[index].date = date; entries[index].guessed = false }
    }
    private func itemBinding(for id: String) -> Binding<[EntryItem]> {
        Binding(get: { entries.first(where: { $0.id == id })?.items ?? [] }, set: { after in
            guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
            let before = entries[index].items
            entries[index].items = after
            updateItemAmount(before: before, after: after, at: index)
        })
    }
    private func itemTotal(_ items: [EntryItem]) -> Int64? {
        var total: Int64 = 0
        for item in items {
            guard (1...999).contains(item.quantity), item.unitPrice >= 0 else { return nil }
            let line = Int64(item.quantity).multipliedReportingOverflow(by: item.unitPrice)
            guard !line.overflow else { return nil }
            let sum = total.addingReportingOverflow(line.partialValue)
            guard !sum.overflow, sum.partialValue <= Finance.maxKyat else { return nil }; total = sum.partialValue
        }
        return total
    }
    private func updateItemAmount(before: [EntryItem], after: [EntryItem], at index: Int) {
        guard entries.indices.contains(index), let amount = Finance.parseKyat(entries[index].amount, allowZero: true), let oldTotal = itemTotal(before), let newTotal = itemTotal(after) else { return }
        let adjusted = amount.addingReportingOverflow(newTotal - oldTotal)
        guard !adjusted.overflow, adjusted.partialValue >= 0, adjusted.partialValue <= Finance.maxKyat else { return }
        entries[index].amount = String(adjusted.partialValue)
        if adjusted.partialValue == 0 { entries[index].selected = false }
    }
    private func moveItem(from index: Int, item itemIndex: Int, to category: String) {
        guard entries.indices.contains(index), entries[index].items.indices.contains(itemIndex), entries[index].type == .expense,
              entries[index].category != category else { return }
        let item = entries[index].items[itemIndex]
        guard let itemAmount = itemTotal([item]), let sourceAmount = Finance.parseKyat(entries[index].amount) else { error = ValidationError.invalidItems.localizedDescription; return }
        // Keep a receipt discount with the moved line when it was the category's only paid item.
        let transfer = min(itemAmount, sourceAmount)
        guard transfer > 0 else { error = ValidationError.invalidAmount.localizedDescription; return }
        let date = entries[index].date
        if let destination = entries.firstIndex(where: { $0.selected && $0.type == .expense && $0.category == category && $0.date == date }) {
            guard let previous = Finance.parseKyat(entries[destination].amount) else { return }
            let total = previous.addingReportingOverflow(transfer)
            guard !total.overflow, total.partialValue <= Finance.maxKyat else { error = ValidationError.invalidAmount.localizedDescription; return }
            entries[destination].items.append(item); entries[destination].amount = String(total.partialValue)
        } else {
            let scanItem = ScanItem(name: item.name, amount: itemAmount, quantity: item.quantity, unitPrice: item.unitPrice)
            entries.append(ReviewEntry(DraftEntry(type: .expense, amount: Double(transfer), category: category, description: receipt?.merchant ?? category, date: date, items: [scanItem])))
        }
        entries[index].items.remove(at: itemIndex)
        entries[index].amount = String(sourceAmount - transfer)
        if sourceAmount == transfer { entries[index].selected = false }
    }
    private func persist() { guard loaded, !saved else { return }; store.saveDraft(ReviewState(signature: signature, entries: entries, receiptID: receiptID, combinedID: combinedID, editedTranscript: source == .voice ? editedTranscript : nil), owner: owner, key: source.rawValue + "-review") }
    private func mergeByCategory() {
        var merged: [ReviewEntry] = []
        for row in entries {
            if row.selected, let index = merged.firstIndex(where: { $0.selected && $0.type == row.type && $0.category == row.category && $0.date == row.date }), let amount = Finance.parseKyat(row.amount), let existing = Finance.parseKyat(merged[index].amount) {
                let combined = amount.addingReportingOverflow(existing)
                guard !combined.overflow, combined.partialValue <= Finance.maxKyat else { error = ValidationError.invalidAmount.localizedDescription; return }
                merged[index].amount = String(combined.partialValue); merged[index].items += row.items
            } else { merged.append(row) }
        }
        entries = merged
    }
    private func save() async {
        guard !saving else { return }
        saving = true; defer { saving = false }; error = nil
        do {
            guard store.session?.user.id == owner else { throw ValidationError.accountDeleted }
            guard store.saveDraft(ReviewState(signature: signature, entries: entries, receiptID: receiptID, combinedID: combinedID, editedTranscript: source == .voice ? editedTranscript : nil), owner: owner, key: source.rawValue + "-review") else { throw APIError.invalidResponse }
            let isReceipt = receipt?.kind == "receipt"
            var inputs: [TransactionInput] = try selected.map { row in
                guard let amount = Finance.parseKyat(row.amount), row.date <= Finance.date() else { throw ValidationError.invalidAmount }
                let input = TransactionInput(clientId: row.clientID ?? UUID().uuidString.lowercased(), type: row.type, amount: amount, category: row.type == .income ? "Income" : row.category, description: row.description.trimmingCharacters(in: .whitespacesAndNewlines), date: row.date, source: source, transcript: source == .voice ? Finance.apiPrefix(editedTranscript, maxUTF16: 2000) : transcript, receiptId: isReceipt && row.type == .expense ? receiptID : nil, merchant: isReceipt && row.type == .expense ? receipt?.merchant : nil, items: row.type == .income || row.items.isEmpty ? nil : row.items)
                try Finance.validate(input); return input
            }
            if combine, isReceipt, let sum {
                guard inputs.allSatisfy({ $0.type == .expense }), Set(inputs.map(\.date)).count == 1 else { throw ValidationError.invalidText }
                inputs = [TransactionInput(clientId: combinedID, type: inputs[0].type, amount: sum, category: combinedCategory, description: receipt?.merchant ?? "Receipt", date: inputs[0].date, source: .scan, receiptId: receiptID, merchant: receipt?.merchant, items: inputs.flatMap { $0.items ?? [] })]
            }
            guard !inputs.isEmpty else { return }
            try await store.save(inputs, owner: owner, replacing: existingReceipt.map(\.clientId), expected: existingReceipt.isEmpty ? nil : existingReceipt)
            store.clearDraft(owner: owner, key: source.rawValue + "-review"); store.clearDraft(owner: owner, key: source.rawValue)
            saved = true
            onSaved?()
        } catch { self.error = error.localizedDescription }
    }
}


struct CaptureAmountRow: View {
    let title: String
    let detail: String
    let amount: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ViewThatFits(in: .horizontal) {
            if !typeSize.isAccessibilitySize {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    labels.fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 0)
                    value.fixedSize(horizontal: true, vertical: false)
                }
            }
            VStack(alignment: .leading, spacing: 5) { labels; value }
        }
        .frame(maxWidth: .infinity, alignment: .leading).frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var labels: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.body.weight(.semibold))
            if !detail.isEmpty { Text(detail).font(.footnote).foregroundStyle(PeekTheme.muted) }
        }
    }
    private var value: some View {
        Text(amount).font(.body.weight(.semibold)).monospacedDigit()
            .fixedSize(horizontal: false, vertical: true)
    }
}
