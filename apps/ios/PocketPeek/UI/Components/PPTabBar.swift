import SwiftUI

/// The floating bottom bar: two tabs (Home, Budgets) in a white pill with the Mint active pill, and the round
/// Forest "+" that opens Add entry. Only the top-level screens show it; `MainShell` owns it.
struct PPTabBar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var namespace
    @Binding private var selection: AppTab
    private let homeTitle: String
    private let budgetsTitle: String
    private let addLabel: String
    private let onAdd: () -> Void

    init(selection: Binding<AppTab>, homeTitle: String, budgetsTitle: String, addLabel: String,
         onAdd: @escaping () -> Void) {
        _selection = selection
        self.homeTitle = homeTitle
        self.budgetsTitle = budgetsTitle
        self.addLabel = addLabel
        self.onAdd = onAdd
    }

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 0) {
                tab(.home, title: homeTitle, symbol: "house", identifier: "tab-home")
                tab(.budgets, title: budgetsTitle, symbol: "chart.pie", identifier: "tab-budgets")
            }
            .padding(4)
            .frame(height: PP.Size.tabBar)
            .background(PP.Color.card, in: Capsule())
            .overlay { Capsule().strokeBorder(PP.Color.line, lineWidth: 1) }

            Button(action: onAdd) {
                Image(systemName: "plus")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: PP.Size.tabBar, height: PP.Size.tabBar)
                    .background(PP.Color.forest, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(addLabel)
            .accessibilityIdentifier("new-entry")
            .accessibilityShowsLargeContentViewer { Label(addLabel, systemImage: "plus") }
        }
        .padding(.horizontal, PP.Space.screen)
        .padding(.top, 8)
        .padding(.bottom, 4)
        // The bar keeps its size; the Large Content Viewer shows the labels at accessibility sizes.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private func tab(_ tab: AppTab, title: String, symbol: String, identifier: String) -> some View {
        let selected = selection == tab
        return Button {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) { selection = tab }
        } label: {
            VStack(spacing: 2) {
                Image(systemName: symbol)
                    .font(.system(size: 19, weight: .medium))
                    .frame(height: 22)
                Text(title)
                    .ppText(selected ? .captionStrong : .caption, color: selected ? PP.Color.forest : PP.Color.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(selected ? PP.Color.forest : PP.Color.muted)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if selected { Capsule().fill(PP.Color.mint).matchedGeometryEffect(id: "active", in: namespace) }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
        .accessibilityIdentifier(identifier)
        .accessibilityShowsLargeContentViewer { Label(title, systemImage: symbol) }
    }
}

#Preview {
    struct Demo: View {
        @State private var tab = AppTab.home
        var body: some View {
            VStack { Spacer(); PPTabBar(selection: $tab, homeTitle: "Home", budgetsTitle: "Budgets", addLabel: "New entry") {} }
                .background(PP.Color.paper)
        }
    }
    return Demo()
}
