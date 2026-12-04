import SwiftUI
import PocketPeekCore

/// 01 Welcome: what the app does, the language switch, and the two ways in.
struct WelcomeScreen: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dynamicTypeSize) private var typeSize
    let open: (AuthFlow.Page) -> Void

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .center) {
                        AuthBrandMark()
                        Spacer(minLength: PP.Space.m)
                        AuthLanguageMenu()
                    }
                    intro.padding(.top, 44)
                    features.padding(.top, 28)
                    // Very large text: the actions scroll with the page instead of covering it.
                    if typeSize.isAccessibilitySize {
                        actions.padding(.top, PP.Space.xxl)
                    }
                }
                .padding(.horizontal, PP.Space.screenText)
                .padding(.top, PP.Space.m)
                .padding(.bottom, PP.Space.l)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .top)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .ppScreenBackground()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !typeSize.isAccessibilitySize {
                actions
                    .padding(.horizontal, PP.Space.screen)
                    .padding(.top, PP.Space.l)
                    .padding(.bottom, PP.Space.s)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                    .background(PP.Color.paper)
            }
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: PP.Space.m) {
            // The name stays in Latin letters in both languages.
            MonoLabel("Pocket Peek")
            Text(store.text("Know where your kyat goes.", "သင့်ငွေ ဘယ်ကိုသွားလဲ သိထားပါ။"))
                .modifier(AuthDisplayTitle())
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            Text(store.text("Log what you spend and earn by typing it, saying it in Burmese, or taking a photo of the receipt.",
                            "သုံးငွေနဲ့ ဝင်ငွေကို ရိုက်ထည့်ပါ၊ မြန်မာလို ပြောပါ၊ ဒါမှမဟုတ် ပြေစာကို ဓာတ်ပုံရိုက်ပါ။"))
                .ppText(.body, color: PP.Color.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var features: some View {
        VStack(spacing: 0) {
            feature("keyboard", store.text("Type it in seconds", "စက္ကန့်ပိုင်းအတွင်း ရိုက်ထည့်ပါ"))
            feature("mic", store.text("Say it out loud", "အသံနဲ့ ပြောပါ"))
            feature("camera", store.text("Snap a receipt", "ပြေစာကို ဓာတ်ပုံရိုက်ပါ"), last: true)
        }
    }

    private func feature(_ symbol: String, _ title: String, last: Bool = false) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(PP.Color.forest)
                    .frame(width: 24, height: 24)
                    .accessibilityHidden(true)
                Text(title).ppText(.body)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 6)
            .frame(minHeight: 47)
            if !last { Rectangle().fill(PP.Color.line).frame(height: 1).accessibilityHidden(true) }
        }
    }

    private var actions: some View {
        VStack(spacing: 10) {
            PrimaryButton(store.text("Create account", "အကောင့်ဖွင့်မည်")) { open(.createAccount) }
                .accessibilityIdentifier("welcome-create")
            SecondaryButton(store.text("I already have an account", "အကောင့်ရှိပြီးသားပါ")) { open(.signIn) }
                .accessibilityIdentifier("welcome-sign-in")
            AuthPrivacyLink().padding(.top, 2)
        }
    }
}

#Preview { WelcomeScreen { _ in } }
