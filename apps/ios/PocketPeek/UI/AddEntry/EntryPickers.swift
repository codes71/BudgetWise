import SwiftUI
import PocketPeekCore

/// The full category list ("All"): every category the account has, with a search field once the list is long.
struct EntryCategoryPicker: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let title: String
    let current: String
    let onPick: (String) -> Void
    @State private var query = ""

    private var matches: [String] {
        let all = store.entryCategoryChoices(including: current)
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return all }
        return all.filter {
            $0.localizedCaseInsensitiveContains(needle) || store.categoryTitle($0).localizedCaseInsensitiveContains(needle)
        }
    }

    var body: some View {
        let names = matches
        ScrollView {
            LazyVStack(spacing: 0) {
                if store.categories.count > 10 { search.padding(.bottom, PP.Space.m) }
                if names.isEmpty {
                    Text(store.text("No category matches.", "ကိုက်ညီသော အမျိုးအစား မရှိပါ။"))
                        .ppText(.secondary)
                        .padding(.vertical, PP.Space.xxl)
                }
                ForEach(Array(names.enumerated()), id: \.element) { index, name in
                    row(name, isFirst: index == 0, isLast: index == names.count - 1)
                }
            }
            .padding(.horizontal, PP.Space.screen)
            .padding(.top, PP.Space.s)
            .ppScrollBottomPadding()
        }
        .scrollDismissesKeyboard(.interactively)
        .ppSheetNavBar(title, cancelTitle: store.text("Cancel", "မလုပ်တော့ပါ"))
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(PP.Color.paper)
    }

    private var search: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(PP.Color.muted).accessibilityHidden(true)
            TextField(store.text("Search categories", "အမျိုးအစား ရှာမည်"), text: $query)
                .ppText(.body, burmese: query.hasMyanmarScript ? true : nil)
                .autocorrectionDisabled()
                .submitLabel(.search)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 48)
        .background(PP.Color.card, in: RoundedRectangle(cornerRadius: PP.Radius.input, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: PP.Radius.input, style: .continuous).strokeBorder(PP.Color.line, lineWidth: 1) }
    }

    private func row(_ name: String, isFirst: Bool, isLast: Bool) -> some View {
        let selected = name == current
        let label = store.categoryTitle(name)
        return Button {
            onPick(name)
            dismiss()
        } label: {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    CategoryIconTile(category: name)
                    Text(label)
                        .ppText(selected ? .bodyStrong : .body, burmese: label.hasMyanmarScript ? true : nil)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if selected {
                        Image(systemName: "checkmark").font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(PP.Color.forest).accessibilityHidden(true)
                    }
                }
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: PP.Size.entryRow, alignment: .leading)
                if !isLast { PPDivider() }
            }
            .padding(.horizontal, PP.Space.card)
            .background(PP.Color.card)
            .clipShape(CardSegmentShape(position: .init(isFirst: isFirst, isLast: isLast)))
            .overlay { CardSegmentOutline(position: .init(isFirst: isFirst, isLast: isLast)).stroke(PP.Color.line, lineWidth: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The date chooser: Today, Yesterday, or another day from the calendar. Future days cannot be picked.
struct EntryDateSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let date: String
    let onPick: (String) -> Void

    var body: some View {
        let today = EntryDates.today
        let yesterday = EntryDates.yesterday
        ScrollView {
            VStack(alignment: .leading, spacing: PP.Space.l) {
                ChipFlow {
                    Chip(store.text("Today", "ဒီနေ့"), isSelected: date == today) { onPick(today); dismiss() }
                    Chip(store.text("Yesterday", "မနေ့က"), isSelected: date == yesterday) { onPick(yesterday); dismiss() }
                    if date != today, date != yesterday {
                        Chip(EntryDates.medium(date, locale: store.displayLocale), isSelected: true) {}
                    }
                }
                .padding(.horizontal, PP.Space.xs)
                PPCard(verticalPadding: 8) {
                    DatePicker(store.text("Date", "ရက်စွဲ"),
                               selection: Binding(get: { EntryDates.parse(date) ?? Date() },
                                                  set: { onPick(Finance.date($0)) }),
                               in: ...Date(), displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .tint(PP.Color.forest)
                }
            }
            .padding(.horizontal, PP.Space.screen)
            .padding(.top, PP.Space.s)
            .ppScrollBottomPadding()
        }
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            PPNavBar(title: store.text("Choose date", "ရက်စွဲရွေးပါ")) {
                Color.clear.frame(width: PP.Size.touch, height: PP.Size.touch)
            } trailing: {
                TextButton(store.text("Done", "ပြီးပါပြီ")) { dismiss() }.padding(.trailing, 4)
            }
        }
        .background(PP.Color.paper.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(PP.Color.paper)
    }
}

// MARK: Card segments

/// Where a row sits in a card that is drawn row by row, so long lists stay lazy.
struct CardSegmentPosition: Equatable {
    var isFirst: Bool
    var isLast: Bool
}

/// The filled shape of one row of a segmented card: rounded only on the card's outer corners.
struct CardSegmentShape: Shape {
    let position: CardSegmentPosition
    var radius: CGFloat = PP.Radius.card

    func path(in rect: CGRect) -> Path {
        UnevenRoundedRectangle(topLeadingRadius: position.isFirst ? radius : 0,
                               bottomLeadingRadius: position.isLast ? radius : 0,
                               bottomTrailingRadius: position.isLast ? radius : 0,
                               topTrailingRadius: position.isFirst ? radius : 0,
                               style: .continuous).path(in: rect)
    }
}

/// The border of one row of a segmented card: the two sides, plus the top or bottom edge on the end rows.
struct CardSegmentOutline: Shape {
    let position: CardSegmentPosition
    var radius: CGFloat = PP.Radius.card

    func path(in rect: CGRect) -> Path {
        let box = rect.insetBy(dx: 0.5, dy: 0)
        let top = position.isFirst ? box.minY + 0.5 : box.minY
        let bottom = position.isLast ? box.maxY - 0.5 : box.maxY
        let r = min(radius, box.width / 2, box.height)
        var path = Path()
        // Left side, upwards, then the top edge when this is the first row.
        path.move(to: CGPoint(x: box.minX, y: position.isLast ? bottom - r : bottom))
        path.addLine(to: CGPoint(x: box.minX, y: position.isFirst ? top + r : top))
        if position.isFirst {
            path.addQuadCurve(to: CGPoint(x: box.minX + r, y: top), control: CGPoint(x: box.minX, y: top))
            path.addLine(to: CGPoint(x: box.maxX - r, y: top))
            path.addQuadCurve(to: CGPoint(x: box.maxX, y: top + r), control: CGPoint(x: box.maxX, y: top))
        } else {
            path.move(to: CGPoint(x: box.maxX, y: top))
        }
        // Right side, downwards, then the bottom edge when this is the last row.
        path.addLine(to: CGPoint(x: box.maxX, y: position.isLast ? bottom - r : bottom))
        if position.isLast {
            path.addQuadCurve(to: CGPoint(x: box.maxX - r, y: bottom), control: CGPoint(x: box.maxX, y: bottom))
            path.addLine(to: CGPoint(x: box.minX + r, y: bottom))
            path.addQuadCurve(to: CGPoint(x: box.minX, y: bottom - r), control: CGPoint(x: box.minX, y: bottom))
        }
        return path
    }
}

extension View {
    /// Draws one row of a card that is built row by row inside a lazy stack.
    func cardSegment(isFirst: Bool, isLast: Bool) -> some View {
        let position = CardSegmentPosition(isFirst: isFirst, isLast: isLast)
        return background(PP.Color.card, in: CardSegmentShape(position: position))
            .overlay { CardSegmentOutline(position: position).stroke(PP.Color.line, lineWidth: 1) }
    }
}
