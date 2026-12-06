import SwiftUI
import UIKit
import PocketPeekCore

/// 14 Review draft: check the entries from voice or a scan before saving (`ReviewState` in `ReceiptReview.swift`).
struct ReviewDraftScreen: View {
    let entries: [DraftEntry]
    let source: TransactionSource
    let owner: String
    let transcript: String?
    let receipt: ScanResult?
    let image: Data?
    /// The saved rows of a receipt being edited; empty for a new draft.
    let existingReceipt: [TransactionDTO]
    let onSaved: (() -> Void)?

    init(entries: [DraftEntry], source: TransactionSource, owner: String, transcript: String? = nil,
         receipt: ScanResult? = nil, image: Data? = nil, existingReceipt: [TransactionDTO] = [],
         onSaved: (() -> Void)? = nil) {
        self.entries = entries
        self.source = source
        self.owner = owner
        self.transcript = transcript
        self.receipt = receipt
        self.image = image
        self.existingReceipt = existingReceipt
        self.onSaved = onSaved
    }

    var body: some View {
        ReviewDraftContent(original: entries, source: source, owner: owner, transcript: transcript, receipt: receipt,
                           image: image, existingReceipt: existingReceipt, onSaved: onSaved)
    }
}

/// The review screen itself. The scan and voice screens use it directly to add "Retake" and their own discard.
struct ReviewDraftContent: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.addEntryActions) private var flow
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    let original: [DraftEntry]
    let source: TransactionSource
    let owner: String
    var transcript: String? = nil
    var receipt: ScanResult? = nil
    var image: Data? = nil
    var existingReceipt: [TransactionDTO] = []
    var onSaved: (() -> Void)? = nil
    /// Scan only: go back to the camera for another photo.
    var onRetake: (() -> Void)? = nil
    /// Voice only: go back to the microphone while keeping the current draft until another recording succeeds.
    var onRecordAgain: (() -> Void)? = nil
    /// Replaces closing the sheet after "Discard draft" (voice returns to recording).
    var onDiscard: (() -> Void)? = nil

    @State private var state: ReviewState?
    @State private var baseline: [ReviewEntry] = []
    @State private var baselineTranscript = ""
    @State private var saving = false
    @State private var error: String?
    @State private var acceptMismatch = false
    @State private var combine = false
    @State private var combinedCategory = "Other"
    @State private var saved = false
    @State private var savedCount = 0
    @State private var editingEntry: EntryReference?
    @State private var editingItem: EntryItemTarget?
    @State private var choosingCombined = false
    @State private var showConfirmation = false
    @State private var confirmation: Confirmation = .discard
    @State private var showPhoto = false
    @State private var editingTranscript = false
    @FocusState private var transcriptFocused: Bool

    private struct EntryReference: Identifiable { let id: String }
    private enum Confirmation { case discard, retake, recordAgain }

    private var entries: [ReviewEntry] { state?.entries ?? [] }
    private var selected: [ReviewEntry] { entries.filter(\.selected) }
    private var sum: Int64? { state?.selectedTotal }
    private var isReceipt: Bool { receipt?.kind == "receipt" }
    private var target: Int64? { receipt?.total.flatMap(Finance.roundedKyat) }
    private var mismatch: Bool { isReceipt && target != nil && sum != target }
    private var forced: Bool { AddEntryForced.state != nil }
    private var draftKey: String? { ReviewState.draftKey(source: source, existingReceipt: existingReceipt) }
    private var edited: Bool {
        guard let state, !saved else { return false }
        return state.entries != baseline || (state.editedTranscript ?? "") != baselineTranscript || combine || acceptMismatch
    }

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

    private var navTitle: String {
        if !existingReceipt.isEmpty { return store.text("Change items", "ပစ္စည်းများ ပြင်မည်") }
        if source == .voice { return store.text("Review voice entry", "အသံစာရင်းစစ်ဆေးမည်") }
        if isReceipt { return store.text("Review receipt", "ပြေစာစစ်ဆေးမည်") }
        return reviewTitle
    }

    /// Two selected rows of the same type, category and day can be merged into one entry.
    private var canMerge: Bool {
        var seen = Set<String>()
        for row in selected where !seen.insert(row.type.rawValue + "|" + row.category + "|" + row.date).inserted { return true }
        return false
    }

    var body: some View {
        Group {
            if state == nil {
                ProgressView().tint(PP.Color.forest).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if saved {
                savedView
            } else {
                review
            }
        }
        .ppSheetNavBar(navTitle, cancelTitle: store.text("Cancel", "မလုပ်တော့ပါ"), onCancel: cancel) {
            if onRetake != nil, state != nil, !saved {
                TextButton(store.text("Retake", "ပြန်ရိုက်မည်"), action: requestRetake).padding(.trailing, 4)
                    .accessibilityIdentifier("review-retake")
            } else if onRecordAgain != nil, state != nil, !saved {
                TextButton(store.text("Re-record", "အသံပြန်သွင်းမည်"), style: .secondaryMedium, action: requestRecordAgain)
                    .accessibilityIdentifier("voice-record-again")
            }
        }
        .navigationBarBackButtonHidden(true)
        .disabled(saving)
        .interactiveDismissDisabled(saving || edited)
        .sensoryFeedback(.success, trigger: savedCount)
        .task { load() }
        .onChange(of: state?.entries) { _, _ in persist() }
        .onChange(of: state?.editedTranscript) { _, text in
            if let text, text.utf16.count > 2000 { state?.editedTranscript = Finance.apiPrefix(text, maxUTF16: 2000) }
            persist()
        }
        .sheet(item: $editingEntry) { reference in
            ReviewEntryDetailSheet(entry: entryBinding(reference.id),
                                   showsInclude: source != .voice || entries.count > 1 || !selected.contains { $0.id == reference.id },
                                   onDate: { setDate($0, for: reference.id) })
        }
        .sheet(item: $editingItem) { target in itemSheet(target) }
        .sheet(isPresented: $choosingCombined) {
            NavigationStack {
                EntryCategoryPicker(title: store.text("Category", "အမျိုးအစား"), current: combinedCategory) { combinedCategory = $0 }
            }
        }
        .confirmationDialog(confirmationTitle, isPresented: $showConfirmation, titleVisibility: .visible) {
            switch confirmation {
            case .retake:
                Button(store.text("Retake photo", "ဓာတ်ပုံပြန်ရိုက်မည်"), role: .destructive) { onRetake?() }
                Button(store.text("Keep current review", "လက်ရှိ စစ်ဆေးမှုကို ထားမည်"), role: .cancel) {}
            case .recordAgain:
                Button(store.text("Re-record", "အသံပြန်သွင်းမည်")) { onRecordAgain?() }
                Button(store.text("Keep current review", "လက်ရှိ စစ်ဆေးမှုကို ထားမည်"), role: .cancel) {}
            case .discard:
                if existingReceipt.isEmpty {
                    Button(store.text("Keep draft for later", "မူကြမ်းကို နောက်မှဆက်ရေးမည်")) { close() }
                    Button(store.text("Discard draft", "မူကြမ်းဖျက်မည်"), role: .destructive) { discard() }
                } else {
                    Button(store.text("Discard changes", "အပြောင်းအလဲများ ဖျက်မည်"), role: .destructive) { discard() }
                }
                Button(store.text("Keep editing", "ဆက်ပြင်မည်"), role: .cancel) {}
            }
        } message: {
            if confirmation == .retake {
                Text(store.text("A successful new scan will replace your corrections.",
                                "ဓာတ်ပုံအသစ်ကို ဖတ်နိုင်ပါက ပြင်ထားသည့် စာရင်းများကို အစားထိုးပါမည်။"))
            } else if confirmation == .recordAgain {
                Text(store.text("A new recording will replace these words and corrections.",
                                "အသံအသစ်သွင်းပါက ယခုစာသားနှင့် ပြင်ထားသောစာရင်းများကို အစားထိုးပါမည်။"))
            }
        }
    }

    private var confirmationTitle: String {
        if confirmation == .retake { return store.text("Retake photo?", "ဓာတ်ပုံ ပြန်ရိုက်မလား") }
        if confirmation == .recordAgain { return store.text("Record again?", "အသံ ပြန်သွင်းမလား") }
        return existingReceipt.isEmpty ? store.text("Discard this draft?", "ဒီမူကြမ်းကို ဖျက်မလား")
                                       : store.text("Discard your changes?", "ပြင်ထားတာတွေကို ဖျက်မလား")
    }

    // MARK: Review

    private var review: some View {
        let rows = self.rows
        return ScrollView {
            LazyVStack(spacing: 0) {
                header
                if let receipt, existingReceipt.isEmpty, isReceipt, let merchant = receipt.merchant,
                   store.transactions.contains(where: { $0.merchant == merchant && $0.date == receipt.date && $0.receiptId != nil }) {
                    Banner(.notice, message: store.text("A receipt from this merchant and date is already in your ledger. Check for duplicates.",
                                                        "ဒီဆိုင်နဲ့ ဒီရက်စွဲက ပြေစာတစ်ခု ရှိပြီးသားဖြစ်နိုင်လို့ ထပ်နေသလား စစ်ပါ။"))
                        .padding(.bottom, PP.Space.cardGap)
                }
                if mismatch { reconciliation.padding(.bottom, PP.Space.cardGap) }
                if isReceipt, entries.count > 1 || combine { grouping.padding(.bottom, PP.Space.l) }
                if entries.isEmpty {
                    EmptyState(systemImage: "doc.text.magnifyingglass",
                               title: store.text("No entries found", "စာရင်းမတွေ့ပါ"),
                               message: store.text("No entries found. Try a clearer photo or enter it manually.", "စာရင်းမတွေ့ပါ။ ပိုရှင်းတဲ့ပုံကို သုံးပါ သို့မဟုတ် ကိုယ်တိုင်ထည့်ပါ။"))
                } else if source == .voice {
                    ForEach(entries) { entry in
                        voiceEntryCard(entry).padding(.bottom, PP.Space.cardGap)
                    }
                } else {
                    ForEach(rows) { row in rowView(row) }
                }
                if let image { photoDisclosure(image).padding(.top, PP.Space.xs) }
                if let error {
                    Banner(.error, message: error, onDismiss: { self.error = nil }).padding(.top, PP.Space.cardGap)
                }
            }
            .padding(.horizontal, PP.Space.screen)
            .ppScrollBottomPadding()
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) { saveBar }
    }

    @ViewBuilder private var header: some View {
        if let receipt {
            let merchant = receipt.merchant ?? (isReceipt ? store.text("Receipt", "ပြေစာ") : "KPay")
            let date = receipt.date.map { EntryDates.short($0, locale: store.displayLocale) }
            let label = [merchant, date].compactMap { $0 }.joined(separator: " · ")
            let itemCount = selected.reduce(0) { $0 + $1.items.count }
            VStack(spacing: 2) {
                Text(label)
                    .ppText(.monoLabel, burmese: label.hasMyanmarScript ? true : nil)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                if let headerAmount {
                    let spoken = receipt.kind == "payment" ? store.text("Payment", "ငွေပေးချေမှု") : store.text("Receipt total", "ပြေစာစုစုပေါင်း")
                    MoneyText(store.money(headerAmount), variant: .hero, spokenLabel: spoken + ", " + store.money(headerAmount))
                        .frame(maxWidth: .infinity)
                } else {
                    Text(reviewTitle).ppText(.sectionHeading).multilineTextAlignment(.center).padding(.vertical, 6)
                }
                Text(isReceipt && itemCount > 0
                     ? store.text(itemCount == 1 ? "1 item from your receipt" : "\(store.entryCount(itemCount)) items from your receipt",
                                  "ပြေစာမှ ပစ္စည်း \(store.entryCount(itemCount)) ခု ဖတ်ထားသည်")
                     : reviewTitle)
                    .ppText(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, PP.Space.xs)
            .padding(.top, 12)
            .padding(.bottom, 20)
        } else if source == .voice {
            voiceReviewHeader
        } else {
            Text(reviewTitle).ppText(.sectionHeading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, PP.Space.xs)
                .padding(.vertical, PP.Space.m)
        }
    }

    private var voiceReviewHeader: some View {
        let one = selected.count == 1 ? selected.first : nil
        let count = store.entryCount(selected.count)
        let words = state?.editedTranscript ?? ""
        let sourceLabel = store.text("Voice entry", "အသံဖြင့်ထည့်ထားသည်")
        return VStack(spacing: PP.Space.l) {
            VStack(spacing: PP.Space.xs) {
                MonoLabel(one.map { sourceLabel + " · " + EntryDates.short($0.date, locale: store.displayLocale) } ?? sourceLabel)
                if one != nil, let sum {
                    MoneyText(store.money(sum), variant: .hero).frame(maxWidth: .infinity)
                }
                Text(one == nil ? store.text("\(count) entries selected", "ရွေးထားသောစာရင်း \(count) ခု")
                     : one?.type == .income ? store.text("1 income from voice", "အသံမှ ဝင်ငွေ ၁ ခု")
                     : store.text("1 expense from voice", "အသံမှ အသုံးစရိတ် ၁ ခု"))
                    .ppText(.secondary)
                    .multilineTextAlignment(.center)
            }
            if transcript != nil {
                VStack(alignment: .leading, spacing: PP.Space.xs) {
                    HStack {
                        MonoLabel(store.text("What we heard", "အသံမှရသော စာသား"))
                        Spacer(minLength: PP.Space.s)
                        TextButton(editingTranscript ? store.text("Done", "ပြီးပါပြီ") : store.text("Edit words", "စာသားပြင်မည်"),
                                   style: .secondaryStrong) {
                            if editingTranscript { transcriptFocused = false }
                            editingTranscript.toggle()
                        }
                        .accessibilityIdentifier("voice-edit-words")
                    }
                    if editingTranscript {
                        TextField(store.text("Your words", "သင့်စာသား"),
                                  text: Binding(get: { state?.editedTranscript ?? "" }, set: { state?.editedTranscript = $0 }),
                                  axis: .vertical)
                            .lineLimit(1...6)
                            .ppFieldText(.body, burmese: words.hasMyanmarScript ? true : nil)
                            .focused($transcriptFocused)
                            .accessibilityIdentifier("voice-heard")
                            .task { transcriptFocused = true }
                    } else {
                        Text(words).ppText(.body, burmese: words.hasMyanmarScript ? true : nil)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, PP.Space.l)
                .padding(.top, PP.Space.xs)
                .padding(.bottom, PP.Space.l)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(PP.Color.mintSoft, in: RoundedRectangle(cornerRadius: PP.Radius.card))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, PP.Space.m)
        .padding(.bottom, PP.Space.cardGap)
    }

    private func voiceEntryCard(_ entry: ReviewEntry) -> some View {
        PPCard {
            HStack {
                Text(entry.type == .income ? store.text("Income", "ဝင်ငွေ") : store.text("Expense", "အသုံးစရိတ်"))
                    .ppText(.bodyStrong)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: PP.Space.s)
                TextButton(store.text("Edit entry", "စာရင်းပြင်မည်"), style: .secondaryStrong) {
                    transcriptFocused = false
                    editingEntry = EntryReference(id: entry.id)
                }
                .accessibilityIdentifier("voice-edit-entry")
            }
            PPDivider()
            if !entry.selected {
                AddEntryFlag(title: entry.duplicate ? store.text("Already saved", "သိမ်းပြီးသား")
                             : store.text("Not included", "မပါဝင်ပါ"))
                    .padding(.vertical, PP.Space.s)
            }
            LabeledRow(store.text("Amount", "ပမာဏ")) {
                MoneyText(store.money(Finance.parseKyat(entry.amount) ?? 0))
            }
            LabeledRow(store.text("For", "အကြောင်းအရာ")) {
                Text(entry.description).ppText(.body, burmese: entry.description.hasMyanmarScript ? true : nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, PP.Space.s)
            }
            if entry.type == .expense {
                LabeledRow(store.text("Category", "အမျိုးအစား")) {
                    let name = store.categoryTitle(entry.category)
                    Text(name).ppText(.body, burmese: name.hasMyanmarScript ? true : nil)
                }
            }
            LabeledRow(store.text("When", "ရက်စွဲ"), showsDivider: false) {
                VStack(alignment: .leading, spacing: PP.Space.xs) {
                    Text(store.entryDateTitle(entry.date)).ppText(.body)
                    if entry.guessed { AddEntryFlag(title: store.text("Check the date", "ရက်စွဲစစ်ပါ")) }
                }
            }
        }
    }

    // MARK: Grouping

    private var grouping: some View {
        VStack(spacing: PP.Space.cardGap) {
            SegmentedPill(selection: $combine, options: [
                (false, store.text("By category", "အမျိုးအစားအလိုက်")),
                (true, store.text("As one", "တစ်ခုတည်း"))
            ])
            if combine {
                PPCard {
                    Button { choosingCombined = true } label: {
                        LabeledRow(store.text("Category", "အမျိုးအစား"), showsDivider: false) {
                            let name = store.categoryTitle(combinedCategory)
                            Text(name).ppText(.body, burmese: name.hasMyanmarScript ? true : nil).lineLimit(2)
                        } trailing: {
                            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(PP.Color.muted).accessibilityHidden(true)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Text(store.text("Save as one receipt", "ပြေစာတစ်ခုအဖြစ် ပေါင်းသိမ်းမည်"))
                    .ppText(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, PP.Space.xs)
            } else if canMerge {
                SecondaryButton(store.text("Merge entries in the same category", "တူညီတဲ့ အမျိုးအစားတွေ ပေါင်းမည်")) {
                    mutate { try $0.mergeByCategory() }
                }
            }
        }
    }

    private var reconciliation: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(PP.Color.clay).accessibilityHidden(true)
                Text(store.text("Totals differ", "စုစုပေါင်းငွေ ကွာနေသည်")).ppText(.bodyStrong, color: PP.Color.clay)
            }
            .accessibilityAddTraits(.isHeader)
            totalLine(store.text("Selected total", "ရွေးထားတဲ့ စုစုပေါင်း"), amount: sum, role: .ink)
            if let target, let sum {
                totalLine(store.text("Difference", "ကွာဟချက်"), amount: abs(target - sum), role: .clay)
                if target > sum {
                    SecondaryButton(store.text("Add missing amount as Other", "လိုတဲ့ပမာဏကို အခြားအဖြစ်ထည့်မည်")) {
                        mutate { state in
                            state.entries.append(ReviewEntry(DraftEntry(type: .expense, amount: Double(target - sum), category: "Other",
                                                                        description: receipt?.merchant ?? "Receipt adjustment",
                                                                        date: receipt?.date ?? Finance.date())))
                        }
                    }
                }
                Toggle(isOn: $acceptMismatch) {
                    Text(store.text("Use my selected total", "ရွေးထားတဲ့စုစုပေါင်းကို သုံးမည်")).ppText(.body)
                }
                .toggleStyle(.pp)
            }
        }
        .padding(PP.Space.card)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PP.Color.claySoft, in: RoundedRectangle(cornerRadius: PP.Radius.cardSmall, style: .continuous))
    }

    private func totalLine(_ title: String, amount: Int64?, role: MoneyText.Role) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                                                  : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        return layout {
            Text(title).ppText(.body).frame(maxWidth: typeSize.isAccessibilitySize ? nil : .infinity, alignment: .leading)
            if let amount {
                MoneyText(store.money(amount), role: role).layoutPriority(1)
            } else {
                Text(store.text("Check amounts", "ပမာဏစစ်ပါ")).ppText(.bodyStrong, color: PP.Color.clay)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Entry rows (scan)

    /// The entries flattened into one lazy list, so a 100-item receipt builds only the rows on screen.
    private enum Row: Identifiable {
        case header(ReviewEntry, hasBody: Bool)
        case item(entryID: String, index: Int, item: EntryItem)
        case addItem(entryID: String, count: Int)
        case gap(String)

        var id: String {
            switch self {
            case let .header(entry, _): "h-" + entry.id
            case let .item(entryID, index, _): "i-" + entryID + "-" + String(index)
            case let .addItem(entryID, _): "a-" + entryID
            case let .gap(entryID): "g-" + entryID
            }
        }
    }

    private var rows: [Row] {
        var rows: [Row] = []
        for entry in entries {
            let hasBody = entry.selected && (!entry.items.isEmpty || isReceipt)
            rows.append(.header(entry, hasBody: hasBody))
            if hasBody {
                for (index, item) in entry.items.enumerated() { rows.append(.item(entryID: entry.id, index: index, item: item)) }
                rows.append(.addItem(entryID: entry.id, count: entry.items.count))
            }
            rows.append(.gap(entry.id))
        }
        return rows
    }

    @ViewBuilder private func rowView(_ row: Row) -> some View {
        switch row {
        case let .header(entry, hasBody):
            entryHeader(entry, hasBody: hasBody)
                .padding(.horizontal, PP.Space.card)
                .cardSegment(isFirst: true, isLast: !hasBody)
        case let .item(entryID, index, item):
            EntryItemRow(item: item, showsDivider: true) { quantity in
                updateItems(of: entryID) { items in
                    guard items.indices.contains(index) else { return }
                    items[index].quantity = quantity
                }
            } onEdit: {
                editingItem = EntryItemTarget(entryID: entryID, index: index)
            }
            .padding(.horizontal, PP.Space.card)
            .cardSegment(isFirst: false, isLast: false)
        case let .addItem(entryID, count):
            EntryAddItemRow {
                guard count < 100 else { return }
                updateItems(of: entryID) { $0.append(EntryItem(name: "", unitPrice: 0)) }
                editingItem = EntryItemTarget(entryID: entryID, index: count)
            }
            .disabled(count >= 100)
            .padding(.horizontal, PP.Space.card)
            .cardSegment(isFirst: false, isLast: true)
        case .gap:
            Color.clear.frame(height: PP.Space.cardGap)
        }
    }

    private func entryHeader(_ entry: ReviewEntry, hasBody: Bool) -> some View {
        let title: String = {
            if isReceipt { return store.categoryTitle(entry.category) }
            let text = entry.description.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? store.categoryTitle(entry.category) : text
        }()
        let subtitle: String = {
            if isReceipt {
                return store.text(entry.items.count == 1 ? "1 item" : "\(store.entryCount(entry.items.count)) items",
                                  "ပစ္စည်း \(store.entryCount(entry.items.count)) ခု")
            }
            return store.categoryTitle(entry.type == .income ? "Income" : entry.category) + " · " + EntryDates.medium(entry.date, locale: store.displayLocale)
        }()
        let money = Finance.parseKyat(entry.amount, allowZero: true).map(store.money)
        let role: MoneyText.Role = entry.type == .income ? .income : .ink
        let status = entry.duplicate ? store.text("Already saved", "သိမ်းပြီးသား")
            : !entry.selected ? store.text("Excluded", "မထည့်ပါ") : nil
        return VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 4) {
                if receipt?.kind == "history" {
                    Button { mutate { state in
                        if let index = state.entries.firstIndex(where: { $0.id == entry.id }), !state.entries[index].duplicate {
                            state.entries[index].selected.toggle()
                        }
                    } } label: {
                        Image(systemName: entry.selected || entry.duplicate ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 24))
                            .foregroundStyle(entry.duplicate ? PP.Color.muted : PP.Color.forest)
                            .frame(width: PP.Size.touch, height: PP.Size.touch, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(entry.duplicate)
                    .accessibilityLabel(store.text("Include payment", "ငွေပေးချေမှု ထည့်မည်") + " " + entry.description)
                    .accessibilityValue(entry.selected ? store.text("Included", "ထည့်ထားသည်") : status ?? "")
                }
                Button { editingEntry = EntryReference(id: entry.id) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                headerTitle(title).lineLimit(1).fixedSize()
                                Text(subtitle).ppText(.secondary).lineLimit(1).fixedSize()
                                Spacer(minLength: 4)
                                headerMoney(money, raw: entry.amount, role: role).fixedSize()
                                headerChevron
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                headerTitle(title).lineLimit(3).multilineTextAlignment(.leading)
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(subtitle).ppText(.secondary).lineLimit(2)
                                    Spacer(minLength: 4)
                                    headerMoney(money, raw: entry.amount, role: role).layoutPriority(1)
                                    headerChevron
                                }
                            }
                        }
                        if status != nil || (entry.guessed && entry.selected) {
                            HStack(spacing: 6) {
                                if let status { AddEntryFlag(title: status, tone: .quiet) }
                                if entry.guessed, entry.selected { AddEntryFlag(title: store.text("Check the date", "ရက်စွဲစစ်ပါ")) }
                            }
                        }
                    }
                    .padding(.top, 16)
                    .padding(.bottom, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint(store.text("Edit details", "အသေးစိတ်ပြင်မည်"))
            }
            if hasBody { PPDivider() }
        }
        .opacity(entry.selected ? 1 : 0.6)
    }

    private func headerTitle(_ title: String) -> some View {
        Text(title).ppText(.rowMoney, burmese: title.hasMyanmarScript ? true : nil)
    }

    @ViewBuilder private func headerMoney(_ money: String?, raw: String, role: MoneyText.Role) -> some View {
        if let money { MoneyText(money, role: role) } else { Text(raw).ppText(.rowMoney, color: PP.Color.clay).lineLimit(1) }
    }

    private var headerChevron: some View {
        Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
            .foregroundStyle(PP.Color.muted).accessibilityHidden(true)
    }

    @ViewBuilder private func itemSheet(_ target: EntryItemTarget) -> some View {
        if let entry = entries.first(where: { $0.id == target.entryID }), entry.items.indices.contains(target.index) {
            EntryItemEditSheet(item: entry.items[target.index],
                               currentCategory: entry.type == .expense ? entry.category : nil,
                               onChange: { updated in
                                   updateItems(of: target.entryID) { items in
                                       guard items.indices.contains(target.index) else { return }
                                       items[target.index] = updated
                                   }
                               },
                               onMove: entry.type == .expense ? { category in
                                   mutate { state in
                                       guard let index = state.entries.firstIndex(where: { $0.id == target.entryID }) else { return }
                                       try state.moveItem(from: index, item: target.index, to: category, merchant: receipt?.merchant)
                                   }
                               } : nil,
                               onRemove: {
                                   updateItems(of: target.entryID) { items in
                                       guard items.indices.contains(target.index) else { return }
                                       items.remove(at: target.index)
                                   }
                               })
        }
    }

    private func photoDisclosure(_ data: Data) -> some View {
        PPCard {
            Button { showPhoto.toggle() } label: {
                HStack(spacing: 12) {
                    Image(systemName: "photo").foregroundStyle(PP.Color.forest).accessibilityHidden(true)
                    Text(store.text("Original photo", "မူရင်းဓာတ်ပုံ")).ppText(.bodyMedium, color: PP.Color.forest)
                    Spacer(minLength: 8)
                    Image(systemName: showPhoto ? "chevron.up" : "chevron.down").font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(PP.Color.muted).accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, minHeight: PP.Size.labeledRow)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if showPhoto {
                ReceiptPhoto(data: data, label: store.text("Original photo", "မူရင်းဓာတ်ပုံ"))
                    .frame(maxHeight: 480)
                    .clipShape(RoundedRectangle(cornerRadius: PP.Radius.image, style: .continuous))
                    .padding(.bottom, PP.Space.card)
            }
        }
    }

    // MARK: Save bar and saved state

    private var saveBar: some View {
        let count = selected.count
        let number = store.entryCount(count)
        let addLabel: String
        if count > 1, !combine {
            addLabel = store.text("Save \(number) entries", "စာရင်း \(number) ခု သိမ်းမည်")
        } else if selected.first?.type == .income, !combine {
            addLabel = store.text("Save income", "ဝင်ငွေသိမ်းမည်")
        } else {
            addLabel = store.text("Save expense", "အသုံးစရိတ်သိမ်းမည်")
        }
        return VStack(spacing: PP.Space.s) {
            if !entries.isEmpty {
                if let sum, isReceipt, target == sum {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle").accessibilityHidden(true)
                        Text(store.text("Totals match", "စုစုပေါင်းတူသည်")).ppText(.secondaryStrong, color: PP.Color.forest)
                    }
                    .foregroundStyle(PP.Color.forest)
                } else if count > 0, source != .voice || count > 1 {
                    totalLine(store.text("Selected total", "ရွေးထားတဲ့ စုစုပေါင်း"), amount: sum, role: .ink)
                        .padding(.horizontal, PP.Space.xs)
                }
            }
            PrimaryButton(existingReceipt.isEmpty ? addLabel : store.text("Save changes", "အပြောင်းအလဲများသိမ်းမည်"), isLoading: saving) {
                Task { await save() }
            }
            .disabled(saving || count == 0 || sum == nil || (mismatch && !acceptMismatch))
            .accessibilityIdentifier(source == .voice ? "voice-save" : "receipt-save")
        }
        .padding(.horizontal, PP.Space.screen)
        .padding(.top, PP.Space.m)
        .padding(.bottom, PP.Space.s)
        .frame(maxWidth: .infinity)
        .background(PP.Color.paper)
        .overlay(alignment: .top) { PPDivider() }
    }

    private var savedView: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                EmptyState(systemImage: "checkmark", title: store.text("Entries saved", "စာရင်းသိမ်းပြီးပါပြီ"))
                let rows = selected
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    EntryRow(category: row.category, income: row.type == .income,
                             title: row.description, subtitle: store.categoryTitle(row.type == .income ? "Income" : row.category),
                             amount: Finance.parseKyat(row.amount).map(store.money), showsDivider: index < rows.count - 1)
                        .padding(.horizontal, PP.Space.card)
                        .cardSegment(isFirst: index == 0, isLast: index == rows.count - 1)
                }
            }
            .padding(.horizontal, PP.Space.screen)
            .ppScrollBottomPadding()
        }
        .ppBottomBar { PrimaryButton(store.text("Done", "ပြီးပါပြီ")) { close() } }
    }

    // MARK: Behaviour

    private func load() {
        guard state == nil else { return }
        var restored = ReviewState.restore(entries: original, owner: owner, source: source, receipt: receipt,
                                           transcript: transcript, existingReceipt: existingReceipt, store: store)
        // Amounts typed in an older version may hold grouping or text: keep what parses, as plain digits.
        for index in restored.entries.indices {
            if let value = Finance.parseKyat(restored.entries[index].amount, allowZero: true) { restored.entries[index].amount = String(value) }
        }
        baseline = restored.entries
        baselineTranscript = restored.editedTranscript ?? ""
        let alreadySaved = existingReceipt.isEmpty && isReceipt && store.transactions.contains { $0.receiptId == restored.receiptID }
        state = restored
        if alreadySaved || AddEntryForced.state == "saved" {
            saved = true
            if alreadySaved { onSaved?() }
        } else {
            persist()
        }
    }

    private func persist() {
        guard let state, let draftKey, !saved, !forced else { return }
        store.saveDraft(state, owner: owner, key: draftKey)
    }

    private func mutate(_ change: (inout ReviewState) throws -> Void) {
        guard var next = state else { return }
        do {
            try change(&next)
            state = next
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Item edits go through `ReviewEntry.updateItems`, which moves the entry amount by the same difference.
    private func updateItems(of entryID: String, _ change: (inout [EntryItem]) -> Void) {
        mutate { state in
            guard let index = state.entries.firstIndex(where: { $0.id == entryID }) else { return }
            var items = state.entries[index].items
            change(&items)
            state.entries[index].updateItems(items)
        }
    }

    private func entryBinding(_ id: String) -> Binding<ReviewEntry> {
        Binding(get: {
            entries.first { $0.id == id } ?? ReviewEntry(DraftEntry(type: .expense, amount: 0, category: "Other", description: "", date: Finance.date()))
        }, set: { updated in
            guard let index = state?.entries.firstIndex(where: { $0.id == id }) else { return }
            state?.entries[index] = updated
        })
    }

    /// A receipt has one date: changing it on one entry changes them all.
    private func setDate(_ date: String, for id: String) {
        mutate { state in
            if isReceipt {
                for index in state.entries.indices { state.entries[index].date = date; state.entries[index].guessed = false }
            } else if let index = state.entries.firstIndex(where: { $0.id == id }) {
                state.entries[index].date = date
                state.entries[index].guessed = false
            }
        }
    }

    private func cancel() {
        transcriptFocused = false
        guard edited else { close(); return }
        confirmation = .discard
        showConfirmation = true
    }

    private func requestRetake() {
        guard let state, let onRetake, !saving else { return }
        guard edited || state.hasCorrections(comparedWith: original) else { onRetake(); return }
        confirmation = .retake
        showConfirmation = true
    }

    private func requestRecordAgain() {
        guard let state, let onRecordAgain, !saving else { return }
        transcriptFocused = false
        let wordsChanged = (state.editedTranscript ?? "") != (transcript ?? "")
        guard edited || wordsChanged || state.hasCorrections(comparedWith: original) else { onRecordAgain(); return }
        confirmation = .recordAgain
        showConfirmation = true
    }

    private func close() {
        if let close = flow.close { close() } else { dismiss() }
    }

    private func discard() {
        if !forced {
            if let draftKey { store.clearDraft(owner: owner, key: draftKey) }
            if existingReceipt.isEmpty, onDiscard == nil { store.clearDraft(owner: owner, key: source.rawValue) }
        }
        if let onDiscard { onDiscard() } else { close() }
    }

    private func save() async {
        guard !saving, let state, !selected.isEmpty else { return }
        saving = true
        defer { saving = false }
        error = nil
        do {
            try await state.save(owner: owner, source: source, receipt: receipt, transcript: transcript,
                                 existingReceipt: existingReceipt, combinedCategory: combine && isReceipt ? combinedCategory : nil,
                                 acceptMismatch: acceptMismatch, store: store)
            saved = true
            savedCount += 1
            onSaved?()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: Entry details

/// The fields of one draft entry: include, type, amount, description, category and date.
struct ReviewEntryFields: View {
    @EnvironmentObject private var store: AppStore
    @Binding var entry: ReviewEntry
    let showsInclude: Bool
    let onDate: (String) -> Void
    @State private var choosingCategory = false
    @State private var choosingDate = false

    private var amountDigits: Binding<String> {
        Binding(get: { Keypad.normalized(entry.amount) }, set: { entry.amount = $0.isEmpty ? "0" : $0 })
    }

    var body: some View {
        if showsInclude {
            Toggle(isOn: $entry.selected) {
                Text(entry.duplicate ? store.text("Already saved", "သိမ်းပြီးသား") : store.text("Include entry", "ဒီစာရင်းထည့်မည်")).ppText(.body)
            }
            .toggleStyle(.pp)
            .disabled(entry.duplicate)
            .frame(minHeight: PP.Size.labeledRow)
            if entry.selected { PPDivider() }
        }
        if entry.selected {
            SegmentedPill(selection: $entry.type, options: [
                (TransactionType.expense, store.text("Expense", "အသုံးစရိတ်")),
                (TransactionType.income, store.text("Income", "ဝင်ငွေ"))
            ])
            .padding(.vertical, PP.Space.m)
            PPDivider()
            LabeledRow(store.text("Amount", "ပမာဏ")) {
                KyatDigitsField(digits: amountDigits, placeholder: store.myanmarDigits ? "၀" : "0",
                                label: store.text("Amount (Ks)", "ပမာဏ (ကျပ်)"))
                    .accessibilityIdentifier("review-entry-amount")
            } trailing: {
                Text("Ks").ppText(.rowUnit, color: PP.Color.muted)
            }
            LabeledRow(store.text("For", "အကြောင်းအရာ")) {
                TextField(store.text("Description", "အကြောင်းအရာ"), text: $entry.description, axis: .vertical)
                    .lineLimit(1...3)
                    .ppFieldText(.body, burmese: entry.description.hasMyanmarScript ? true : nil)
            }
            if entry.type == .expense {
                Button { choosingCategory = true } label: {
                    LabeledRow(store.text("Category", "အမျိုးအစား")) {
                        let name = store.categoryTitle(entry.category)
                        Text(name).ppText(.body, burmese: name.hasMyanmarScript ? true : nil).lineLimit(2).multilineTextAlignment(.leading)
                    } trailing: {
                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(PP.Color.muted).accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .sheet(isPresented: $choosingCategory) {
                    NavigationStack {
                        EntryCategoryPicker(title: store.text("Category", "အမျိုးအစား"), current: entry.category) { entry.category = $0 }
                    }
                }
            }
            Button { choosingDate = true } label: {
                LabeledRow(store.text("When", "ရက်စွဲ"), showsDivider: false) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(store.entryDateTitle(entry.date)).ppText(.body)
                        if entry.guessed { AddEntryFlag(title: store.text("Check the date", "ရက်စွဲစစ်ပါ")) }
                    }
                } trailing: {
                    Image(systemName: "calendar").font(.system(size: 16)).foregroundStyle(PP.Color.muted).accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $choosingDate) {
                EntryDateSheet(date: entry.date, onPick: onDate)
            }
            .onChange(of: entry.description) { _, text in
                // 200 UTF-16 units on one line, as the service requires.
                let cleaned = Finance.apiPrefix(text.split(whereSeparator: \.isNewline).joined(separator: " "), maxUTF16: 200)
                if cleaned != text { entry.description = cleaned }
            }
        }
    }
}

/// The details of one scanned entry, opened from its header in the review list.
private struct ReviewEntryDetailSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Binding var entry: ReviewEntry
    let showsInclude: Bool
    let onDate: (String) -> Void

    var body: some View {
        ScrollView {
            PPCard { ReviewEntryFields(entry: $entry, showsInclude: showsInclude, onDate: onDate) }
                .padding(.horizontal, PP.Space.screen)
                .padding(.top, PP.Space.s)
                .ppScrollBottomPadding()
        }
        .scrollDismissesKeyboard(.interactively)
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            PPNavBar(title: store.text("Edit details", "အသေးစိတ်ပြင်မည်")) {
                Color.clear.frame(width: PP.Size.touch, height: PP.Size.touch)
            } trailing: {
                TextButton(store.text("Done", "ပြီးပါပြီ")) { dismiss() }.padding(.trailing, 4)
            }
        }
        .background(PP.Color.paper.ignoresSafeArea())
        .ppErrorBanner()
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(PP.Color.paper)
    }
}

/// A receipt photo decoded off the main view build.
struct ReceiptPhoto: View {
    let data: Data
    let label: String
    @State private var photo: UIImage?

    var body: some View {
        Group {
            if let photo {
                Image(uiImage: photo).resizable().scaledToFit().accessibilityLabel(label)
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 120)
            }
        }
        .task(id: data) { photo = UIImage(data: data) }
    }
}
