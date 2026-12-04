import SwiftUI
import PocketPeekCore

/// 10 Receipt detail. Pushed. Shows the entries that share `receiptID` (`TransactionDTO.receiptId`).
///
/// Each saved entry is a card: its category and amount (tap to edit that entry), then its items. The cards are
/// drawn slice by slice in a `LazyVStack`, so a receipt with a hundred items stays light.
struct ReceiptDetailScreen: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    let receiptID: String
    @State private var confirmsDelete = false
    @State private var owner = ""
    @State private var revision = 0
    @State private var cache = HomeCache<Int, [TransactionDTO]>()

    private enum Line: Identifiable {
        case entry(TransactionDTO, CardPosition)
        case item(id: String, EntryItem, CardPosition)
        case gap(String)

        var id: String {
            switch self {
            case let .entry(row, _): "entry-" + row.clientId
            case let .item(id, _, _): id
            case let .gap(id): id
            }
        }
    }

    var body: some View {
        let rows = cache.value(for: revision) { HomeMath.ordered(store.transactions.filter { $0.receiptId == receiptID }) }
        Group {
            if rows.isEmpty {
                ScrollView {
                    EmptyState(systemImage: CategoryIcon.receipt,
                               title: store.text("Receipt unavailable", "ပြေစာ မရှိပါ"),
                               message: store.text("It may have been deleted or changed on another device.",
                                                   "ဖျက်လိုက်ခြင်း သို့မဟုတ် အခြားစက်မှာ ပြင်လိုက်ခြင်း ဖြစ်နိုင်ပါတယ်။"))
                        .padding(.top, PP.Space.xxxl)
                }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        header(rows)
                        ForEach(lines(rows)) { line in
                            switch line {
                            case let .entry(row, position): entryRow(row, position: position)
                            case let .item(_, item, position): itemRow(item, position: position)
                            case .gap: Color.clear.frame(height: PP.Space.cardGap).accessibilityHidden(true)
                            }
                        }
                    }
                    .ppScrollBottomPadding()
                }
                .ppBottomBar {
                    DestructiveButton(store.text("Delete receipt", "ပြေစာဖျက်မည်")) { confirmsDelete = true }
                        .disabled(owner.isEmpty)
                        .accessibilityIdentifier("delete-receipt")
                }
            }
        }
        .ppPushedNavBar(store.text("Receipt", "ပြေစာ")) {
            if !rows.isEmpty {
                TextButton(store.text("Edit", "ပြင်မည်")) { router.edit(rows) }
                    .padding(.trailing, PP.Space.xs)
                    .disabled(owner.isEmpty)
                    .accessibilityLabel(store.text("Edit receipt", "ပြေစာ ပြင်မည်"))
                    .accessibilityIdentifier("edit-receipt")
            }
        }
        .onReceive(store.$snapshot) { _ in revision &+= 1 }
        .task { if owner.isEmpty { owner = store.session?.user.id ?? "" } }
        .confirmationDialog(store.text("Delete all entries from this receipt?", "ဒီပြေစာထဲက စာရင်းအားလုံး ဖျက်မလား"),
                            isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button(store.text("Delete receipt", "ပြေစာဖျက်မည်"), role: .destructive) {
                let deleteOwner = owner
                Task { await store.delete(rows, owner: deleteOwner); dismiss() }
            }
            Button(store.text("Cancel", "မလုပ်တော့ပါ"), role: .cancel) {}
        }
    }

    private func lines(_ rows: [TransactionDTO]) -> [Line] {
        var lines: [Line] = []
        for (index, row) in rows.enumerated() {
            if index > 0 { lines.append(.gap("gap-\(index)")) }
            let items = row.items ?? []
            lines.append(.entry(row, .at(0, of: items.count + 1)))
            for (offset, item) in items.enumerated() {
                lines.append(.item(id: "item-\(row.clientId)-\(offset)", item, .at(offset + 1, of: items.count + 1)))
            }
        }
        return lines
    }

    // MARK: Header

    private func header(_ rows: [TransactionDTO]) -> some View {
        let merchant = (rows.first?.merchant ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let date = rows.first.map { DayLabeler(store: store).date($0.date) } ?? ""
        let caption = merchant.isEmpty ? date : merchant + " · " + date
        let total = store.amount(rows, type: .expense)
        let items = rows.reduce(0) { $0 + ($1.items?.count ?? 0) }
        let itemText = store.text(items == 1 ? "1 item" : "\(store.count(items)) items", "ပစ္စည်း \(store.count(items)) ခု")
        let savedText = store.text(rows.count == 1 ? "saved as 1 entry" : "saved as \(store.count(rows.count)) entries",
                                   "စာရင်း \(store.count(rows.count)) ခုအဖြစ် သိမ်းထားသည်")
        return VStack(alignment: .leading, spacing: 0) {
            Text(caption)
                .ppText(.monoLabel, burmese: caption.hasMyanmarScript ? true : nil)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            MoneyText(store.money(total), variant: .hero, spokenLabel: store.text("Receipt total", "ပြေစာစုစုပေါင်း") + ", " + store.money(total))
            HStack(alignment: .center, spacing: PP.Space.m) {
                ReceiptGlyph()
                Text(items > 0 ? itemText + " · " + savedText : savedText)
                    .ppText(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, PP.Space.m)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, PP.Space.screenText)
        .padding(.top, PP.Space.l)
        .padding(.bottom, PP.Space.xxl)
    }

    // MARK: Rows

    private func entryRow(_ row: TransactionDTO, position: CardPosition) -> some View {
        let title = store.categoryTitle(row.category)
        let amount = store.money(row.amountKyat)
        // Large text, or a figure from 100 billion kyat up: the amount moves under the category.
        let stacked = typeSize.isAccessibilitySize || amount.count > 17
        return Button { router.edit([row]) } label: {
            VStack(spacing: 0) {
                HStack(alignment: stacked ? .top : .center, spacing: PP.Space.m) {
                    CategoryIconTile(category: row.category, income: row.type == .income)
                    if stacked {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(title).ppText(.bodyStrong, burmese: title.hasMyanmarScript ? true : nil).lineLimit(3)
                            MoneyText(amount)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Text(title).ppText(.bodyStrong, burmese: title.hasMyanmarScript ? true : nil).lineLimit(2)
                            .frame(minWidth: 84, maxWidth: .infinity, alignment: .leading)
                        MoneyText(amount).layoutPriority(1)
                    }
                }
                .padding(.vertical, PP.Space.s)
                .frame(maxWidth: .infinity, minHeight: PP.Size.entryRow, alignment: .leading)
                if !position.isLast { PPDivider() }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(store.text("Edit entry", "စာရင်းပြင်မည်"))
        .homeCardSlice(position)
        .padding(.horizontal, PP.Space.screen)
    }

    private func itemRow(_ item: EntryItem, position: CardPosition) -> some View {
        let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = name.isEmpty ? store.text("Item", "ပစ္စည်း") : name
        // The saved amount is quantity times unit price; a product too large for the ledger is capped.
        let product = Int64(item.quantity).multipliedReportingOverflow(by: item.unitPrice)
        let amount = product.overflow ? Finance.maxKyat : HomeMath.clamp(product.partialValue)
        let number = MoneyText.split(store.money(amount)).number
        let detail = item.quantity == 1 ? nil : store.count(item.quantity) + " × " + store.money(item.unitPrice)
        return VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: PP.Space.m) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).ppText(.body, burmese: title.hasMyanmarScript ? true : nil)
                        .lineLimit(3).fixedSize(horizontal: false, vertical: true)
                    if let detail {
                        Text(detail).ppText(.secondary, burmese: detail.hasMyanmarScript ? true : nil).lineLimit(1).minimumScaleFactor(0.6)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(number).ppText(.body, color: PP.Color.muted, burmese: number.hasMyanmarScript ? true : nil)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .frame(maxWidth: 170, alignment: .trailing)
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityLabel(number + " " + store.text("kyat", "ကျပ်"))
            }
            .padding(.vertical, PP.Space.m)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            if !position.isLast { PPDivider() }
        }
        .accessibilityElement(children: .combine)
        .homeCardSlice(position)
        .padding(.horizontal, PP.Space.screen)
    }
}

/// The small paper receipt beside the item count. A drawing, not the photo: saved receipts keep no image.
private struct ReceiptGlyph: View {
    var body: some View {
        VStack(spacing: 4) {
            Capsule().fill(PP.Color.grabber).frame(width: 16, height: 3)
            ForEach(0..<4, id: \.self) { _ in Capsule().fill(PP.Color.line).frame(height: 2) }
            Capsule().fill(PP.Color.grabber).frame(width: 14, height: 3).frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 7)
        .frame(width: 40, height: 52)
        .background(PP.Color.card, in: RoundedRectangle(cornerRadius: PP.Radius.image, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: PP.Radius.image, style: .continuous).strokeBorder(PP.Color.line, lineWidth: 1) }
        .accessibilityHidden(true)
    }
}
