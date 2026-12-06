import SwiftUI

extension View {
    /// Pins an action area (usually the screen's `PrimaryButton`) above the home indicator and the keyboard.
    ///
    /// The bar sits in the bottom safe area, so scroll content ends above it, the home indicator never covers
    /// it, and it rides up with the keyboard. Use it instead of padding a button by hand.
    func ppBottomBar<Bar: View>(@ViewBuilder _ bar: () -> Bar) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: PP.Space.s) { bar() }
                .padding(.horizontal, PP.Space.screen)
                .padding(.top, PP.Space.m)
                .padding(.bottom, PP.Space.s)
                .frame(maxWidth: .infinity)
                .background(PP.Color.paper)
        }
    }

    /// Bottom padding for the last element of a scrolling screen, so it clears the home indicator comfortably.
    func ppScrollBottomPadding() -> some View {
        padding(.bottom, PP.Space.xxl)
    }
}

#Preview {
    ScrollView {
        Text("Content").ppText(.body).padding(20).ppScrollBottomPadding()
    }
    .frame(maxWidth: .infinity)
    .ppScreenBackground()
    .ppBottomBar { PrimaryButton("Save expense") {} }
}
