import SwiftUI
import UIKit

/// The 52pt bar at the top of pushed screens and sheets: a leading control, a centred title, trailing actions.
///
/// Screens normally use the modifiers below instead of this view:
/// - `.ppPushedNavBar("Title")` on a screen pushed in a `NavigationStack` (round back chevron, swipe-back kept).
/// - `.ppSheetNavBar("Title", cancelTitle: ...)` on the root of a sheet ("Cancel" on the left).
///
/// The system navigation bar is hidden on purpose: on current iOS it wraps toolbar items in glass capsules,
/// which would double up with the design's own white round buttons.
struct PPNavBar<Leading: View, Trailing: View>: View {
    private let title: String
    private let showsGrabber: Bool
    private let leading: Leading
    private let trailing: Trailing

    init(title: String, showsGrabber: Bool = false,
         @ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.showsGrabber = showsGrabber
        self.leading = leading()
        self.trailing = trailing()
    }

    var body: some View {
        VStack(spacing: 0) {
            if showsGrabber {
                Capsule().fill(PP.Color.grabber).frame(width: 36, height: 5).padding(.top, 8).accessibilityHidden(true)
            }
            ZStack {
                Text(title)
                    .ppText(.bodyStrong, burmese: title.hasMyanmarScript ? true : nil)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, 100)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 8) {
                    leading
                    Spacer(minLength: 8)
                    HStack(spacing: 8) { trailing }
                }
            }
            .padding(.leading, PP.Space.screen)
            .padding(.trailing, PP.Space.screen)
            .padding(.top, 4)
            .padding(.bottom, 8)
            .frame(minHeight: PP.Size.navBar)
        }
        .frame(maxWidth: .infinity)
        .background(PP.Color.paper)
        // The bar keeps its shape at very large text sizes; the Large Content Viewer covers its buttons.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

private struct PushedNavBarModifier<Trailing: View>: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    let title: String
    let onBack: (() -> Void)?
    let trailing: Trailing

    func body(content: Content) -> some View {
        content
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                PPNavBar(title: title) {
                    IconCircleButton(.back, label: locale.isBurmese ? "နောက်သို့" : "Back") {
                        if let onBack { onBack() } else { dismiss() }
                    }
                } trailing: { trailing }
            }
            .background(PP.Color.paper.ignoresSafeArea())
    }
}

private struct SheetNavBarModifier<Trailing: View>: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let cancelTitle: String
    let showsGrabber: Bool
    let onCancel: (() -> Void)?
    let trailing: Trailing

    func body(content: Content) -> some View {
        content
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                PPNavBar(title: title, showsGrabber: showsGrabber) {
                    TextButton(cancelTitle) { if let onCancel { onCancel() } else { dismiss() } }
                        .padding(.leading, 4)
                } trailing: { trailing }
            }
            .background(PP.Color.paper.ignoresSafeArea())
    }
}

extension View {
    /// The bar for a pushed screen: round back chevron, centred title, optional trailing actions.
    /// - Parameter onBack: replaces the default pop (use it to confirm unsaved input first).
    func ppPushedNavBar<Trailing: View>(_ title: String, onBack: (() -> Void)? = nil,
                                        @ViewBuilder trailing: () -> Trailing) -> some View {
        modifier(PushedNavBarModifier(title: title, onBack: onBack, trailing: trailing()))
    }

    func ppPushedNavBar(_ title: String, onBack: (() -> Void)? = nil) -> some View {
        modifier(PushedNavBarModifier(title: title, onBack: onBack, trailing: EmptyView()))
    }

    /// The bar for the first screen of a sheet: a text "Cancel" on the left, centred title, trailing actions.
    /// - Parameters:
    ///   - cancelTitle: pass `store.text("Cancel", "မလုပ်တော့ပါ")`.
    ///   - showsGrabber: draws the design's grabber. Leave it off when the sheet shows the system drag indicator.
    ///   - onCancel: replaces the default dismiss (use it to confirm unsaved input first).
    func ppSheetNavBar<Trailing: View>(_ title: String, cancelTitle: String, showsGrabber: Bool = false,
                                       onCancel: (() -> Void)? = nil,
                                       @ViewBuilder trailing: () -> Trailing) -> some View {
        modifier(SheetNavBarModifier(title: title, cancelTitle: cancelTitle, showsGrabber: showsGrabber,
                                     onCancel: onCancel, trailing: trailing()))
    }

    func ppSheetNavBar(_ title: String, cancelTitle: String, showsGrabber: Bool = false,
                       onCancel: (() -> Void)? = nil) -> some View {
        modifier(SheetNavBarModifier(title: title, cancelTitle: cancelTitle, showsGrabber: showsGrabber,
                                     onCancel: onCancel, trailing: EmptyView()))
    }

    /// The Paper background behind a whole screen, under the safe areas too.
    func ppScreenBackground() -> some View {
        background(PP.Color.paper.ignoresSafeArea())
    }
}

/// Keeps the edge swipe-back gesture alive while the system navigation bar and back button are hidden.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        viewControllers.count > 1
    }
}

#Preview("Pushed") {
    NavigationStack {
        ScrollView { Text("Content").ppText(.body).padding(20) }
            .ppPushedNavBar("All entries") { IconCircleButton(.search, label: "Search") {} }
    }
}

#Preview("Sheet") {
    NavigationStack {
        ScrollView { Text("Content").ppText(.body).padding(20) }
            .ppSheetNavBar("New entry", cancelTitle: "Cancel", showsGrabber: true) {
                IconCircleButton(.camera, label: "Scan a receipt") {}
                IconCircleButton(.microphone, label: "Say it") {}
            }
    }
}
