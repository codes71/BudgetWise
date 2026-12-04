import SwiftUI
import PocketPeekCore

/// One receipt item: its name, a quantity stepper (1 to 999) and the line total. Tapping the name or the
/// total opens the item for editing.
struct EntryItemRow: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dynamicTypeSize) private var typeSize
    let item: EntryItem
    let showsDivider: Bool
    let onQuantity: (Int) -> Void
    let onEdit: () -> Void

    private var displayName: String {
        item.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? store.text("New item", "ပစ္စည်းအသစ်") : item.name
    }

    /// `nil` when quantity times price does not fit: the row then shows a dash instead of a wrong figure.
    private var lineTotal: Int64? { entryItemTotal([item]) }

    private var needsPriceCheck: Bool { item.unitPrice <= 0 || lineTotal == nil }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 8) {
                        nameButton
                        HStack(spacing: 8) { stepper; Spacer(minLength: 8); totalButton }
                    }
                } else {
                    HStack(spacing: 12) {
                        nameButton
                        stepper
                        totalButton.frame(minWidth: 64, maxWidth: 104, alignment: .trailing).fixedSize(horizontal: true, vertical: false)
                    }
                }
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: PP.Size.entryRow, alignment: .leading)
            if showsDivider { PPDivider() }
        }
    }

    private var nameButton: some View {
        Button(action: onEdit) {
            VStack(alignment: .leading, spacing: 6) {
                Text(displayName)
                    .ppText(.body, burmese: displayName.hasMyanmarScript ? true : nil)
                    .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                    .multilineTextAlignment(.leading)
                if needsPriceCheck { AddEntryFlag(title: store.text("Check price", "ဈေးနှုန်းစစ်ပါ")) }
            }
            .frame(maxWidth: .infinity, minHeight: PP.Size.touch, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(displayName)
        .accessibilityHint(store.text("Edit item", "ပစ္စည်းပြင်မည်"))
    }

    private var totalButton: some View {
        Button(action: onEdit) {
            Text(lineTotal.map { MoneyText.split(store.money($0)).number } ?? "—")
                .ppText(.inlineMoney, burmese: store.myanmarDigits ? true : nil)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(minHeight: PP.Size.touch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(lineTotal.map { store.money($0) } ?? store.text("Check price", "ဈေးနှုန်းစစ်ပါ"))
        .accessibilityHint(store.text("Edit item", "ပစ္စည်းပြင်မည်"))
    }

    private var stepper: some View {
        let quantity = min(max(item.quantity, 1), 999)
        return HStack(spacing: 0) {
            stepButton("minus", label: store.text("One fewer", "တစ်ခုလျှော့မည်"), enabled: quantity > 1) { onQuantity(quantity - 1) }
            Text(store.entryCount(quantity))
                .ppText(.bodyStrong, burmese: store.myanmarDigits ? true : nil)
                .lineLimit(1)
                .frame(minWidth: 24)
                .fixedSize()
                .accessibilityLabel(store.text("Quantity", "အရေအတွက်") + " " + store.entryCount(quantity))
            stepButton("plus", label: store.text("One more", "တစ်ခုတိုးမည်"), enabled: quantity < 999) { onQuantity(quantity + 1) }
        }
        // The stepper keeps its size: the name beside it is what grows with text size.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func stepButton(_ symbol: String, label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(enabled ? PP.Color.forest : PP.Color.grabber)
                .frame(width: 32, height: 32)
                .overlay { Circle().strokeBorder(PP.Color.line, lineWidth: 1) }
                // 32pt drawn, 40 by 44 tappable.
                .frame(width: 40, height: PP.Size.touch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}

/// The "Add item" row that closes an item list.
struct EntryAddItemRow: View {
    @EnvironmentObject private var store: AppStore
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "plus").font(.system(size: 14, weight: .semibold))
                Text(store.text("Add item", "ပစ္စည်းထည့်မည်")).ppText(.bodyMedium, color: PP.Color.forest)
            }
            .foregroundStyle(PP.Color.forest)
            .frame(maxWidth: .infinity, minHeight: PP.Size.labeledRow, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Identifies the item being edited in a sheet. `entryID` is empty in the entry editor, which has one list.
struct EntryItemTarget: Identifiable, Equatable {
    var entryID: String = ""
    var index: Int
    var id: String { entryID + ":" + String(index) }
}

/// Edits one receipt item: name, quantity, unit price, and optionally its category or removal.
struct EntryItemEditSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var item: EntryItem
    @State private var price: String
    @State private var choosingCategory = false
    /// Set once the sheet has handed its result back, so a later dismissal does not write a stale item.
    @State private var closed = false
    @FocusState private var focus: Field?
    private let currentCategory: String?
    private let onChange: (EntryItem) -> Void
    private let onMove: ((String) -> Void)?
    private let onRemove: () -> Void
    private enum Field { case name, quantity, price }

    /// - Parameters:
    ///   - currentCategory: the category the item sits in; pass it with `onMove` to offer "Move to category".
    init(item: EntryItem, currentCategory: String? = nil, onChange: @escaping (EntryItem) -> Void,
         onMove: ((String) -> Void)? = nil, onRemove: @escaping () -> Void) {
        _item = State(initialValue: item)
        _price = State(initialValue: item.unitPrice > 0 ? String(min(item.unitPrice, Finance.maxKyat)) : "")
        self.currentCategory = currentCategory
        self.onChange = onChange
        self.onMove = onMove
        self.onRemove = onRemove
    }

    private var lineTotal: Int64? { entryItemTotal([item]) }

    var body: some View {
        ScrollView {
            VStack(spacing: PP.Space.cardGap) {
                PPCard {
                    LabeledRow(store.text("Item", "ပစ္စည်း")) {
                        TextField(store.text("Item name", "ပစ္စည်းအမည်"), text: $item.name, axis: .vertical)
                            .lineLimit(1...4)
                            .ppFieldText(.body, burmese: item.name.hasMyanmarScript ? true : nil)
                            .focused($focus, equals: .name)
                    }
                    LabeledRow(store.text("Quantity", "အရေအတွက်")) {
                        TextField(store.text("Quantity", "အရေအတွက်"), value: $item.quantity, format: .number)
                            .keyboardType(.numberPad)
                            .ppText(.bodyStrong)
                            .focused($focus, equals: .quantity)
                    } trailing: {
                        Stepper(store.text("Adjust quantity", "အရေအတွက်ပြောင်းမည်"), value: $item.quantity, in: 1...999)
                            .labelsHidden().fixedSize()
                    }
                    LabeledRow(store.text("Price", "တစ်ခုဈေး")) {
                        KyatDigitsField(digits: $price, placeholder: store.myanmarDigits ? "၀" : "0",
                                        label: store.text("Unit price (Ks)", "တစ်ခုဈေး (ကျပ်)"))
                            .focused($focus, equals: .price)
                    } trailing: {
                        Text("Ks").ppText(.rowUnit, color: PP.Color.muted)
                    }
                    LabeledRow(store.text("Total", "စုစုပေါင်း"), showsDivider: false) {
                        if let lineTotal {
                            MoneyText(store.money(lineTotal))
                        } else {
                            Text(ValidationError.invalidItems.localizedDescription).ppText(.secondary, color: PP.Color.clay)
                        }
                    }
                }
                if let onMove, let currentCategory {
                    Button { choosingCategory = true } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "folder").foregroundStyle(PP.Color.forest).accessibilityHidden(true)
                            Text(store.text("Move to category", "အမျိုးအစား ပြောင်းမည်")).ppText(.bodyMedium, color: PP.Color.forest)
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(PP.Color.muted).accessibilityHidden(true)
                        }
                        .padding(.horizontal, PP.Space.card)
                        .frame(maxWidth: .infinity, minHeight: PP.Size.labeledRow)
                        .ppCardBackground()
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .sheet(isPresented: $choosingCategory) {
                        NavigationStack {
                            EntryCategoryPicker(title: store.text("Move to category", "အမျိုးအစား ပြောင်းမည်"), current: currentCategory) { category in
                                commit()
                                closed = true
                                onMove(category)
                                dismiss()
                            }
                        }
                        .ppErrorBanner()
                    }
                }
                DestructiveButton(store.text("Remove item", "ပစ္စည်းဖယ်မည်")) {
                    closed = true
                    onRemove()
                    dismiss()
                }
            }
            .padding(.horizontal, PP.Space.screen)
            .padding(.top, PP.Space.s)
            .ppScrollBottomPadding()
        }
        .scrollDismissesKeyboard(.interactively)
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            PPNavBar(title: store.text("Edit item", "ပစ္စည်းပြင်မည်")) {
                Color.clear.frame(width: PP.Size.touch, height: PP.Size.touch)
            } trailing: {
                TextButton(store.text("Done", "ပြီးပါပြီ")) { commit(); closed = true; dismiss() }.padding(.trailing, 4)
            }
        }
        .background(PP.Color.paper.ignoresSafeArea())
        .onChange(of: item.name) { _, name in
            // The service allows 120 UTF-16 units and no line breaks in an item name.
            let cleaned = Finance.apiPrefix(name.replacingOccurrences(of: "\n", with: " "), maxUTF16: 120)
            if cleaned != name { item.name = cleaned; if name.contains("\n") { focus = nil } }
        }
        .onChange(of: item.quantity) { _, quantity in
            let bounded = min(max(quantity, 1), 999)
            if bounded != quantity { item.quantity = bounded }
        }
        .onChange(of: price) { _, digits in item.unitPrice = Int64(digits) ?? 0 }
        .onDisappear { commit() }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(PP.Color.paper)
    }

    private func commit() {
        guard !closed else { return }
        var result = item
        result.quantity = min(max(result.quantity, 1), 999)
        result.unitPrice = min(max(result.unitPrice, 0), Finance.maxKyat)
        onChange(result)
    }
}
