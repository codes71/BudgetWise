import SwiftUI
import PocketPeekCore

/// 04 Get started: language, digits and the optional Burmese voice download.
struct GetStartedScreen: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dynamicTypeSize) private var typeSize
    let onContinue: () -> Void
    let onSkip: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                VStack(alignment: .leading, spacing: PP.Space.xl) {
                    section(store.text("Language", "ဘာသာစကား")) {
                        pair {
                            ChoiceTile(isSelected: store.language != "my", minHeight: 72,
                                       spokenLabel: "English") { store.language = "en" } label: { selected in
                                Text(verbatim: "English")
                                    .ppText(selected ? .bodyStrong : .body,
                                            color: selected ? PP.Color.forest : PP.Color.ink, burmese: false)
                            }
                            ChoiceTile(isSelected: store.language == "my", minHeight: 72,
                                       spokenLabel: "မြန်မာ") { store.language = "my" } label: { selected in
                                Text(verbatim: "မြန်မာ")
                                    .ppText(selected ? .bodyStrong : .body,
                                            color: selected ? PP.Color.forest : PP.Color.ink, burmese: true)
                            }
                        }
                    }
                    section(store.text("Numbers", "ဂဏန်းများ")) {
                        pair {
                            digitsTile(sample: "3,500", title: store.text("Western digits", "အင်္ဂလိပ်ဂဏန်း"), myanmar: false)
                            digitsTile(sample: "၃,၅၀၀", title: store.text("Myanmar digits", "မြန်မာဂဏန်း"), myanmar: true)
                        }
                    }
                    section(store.text("Voice · optional", "အသံ · စိတ်ကြိုက်")) {
                        VoiceSetupCard(voice: store.voice)
                    }
                }
                .padding(.horizontal, PP.Space.screen)
            }
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .ppScrollBottomPadding()
        }
        .scrollBounceBehavior(.basedOnSize)
        .ppScreenBackground()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 4) {
                PrimaryButton(store.text("Continue", "ဆက်လုပ်မည်"), action: onContinue)
                    .accessibilityIdentifier("onboarding-continue")
                TextButton(store.text("Skip for now", "အခု ကျော်မည်"), action: onSkip)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("onboarding-skip")
            }
            .padding(.horizontal, PP.Space.screen)
            .padding(.top, PP.Space.l)
            .padding(.bottom, 4)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .background(PP.Color.paper)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: PP.Space.s) {
            AuthStepIndicator(step: 1, total: 2).padding(.bottom, 4)
            Text(store.text("Your ledger is ready", "သင့်ငွေစာရင်း အဆင်သင့်ဖြစ်ပါပြီ"))
                .ppText(.largeTitle)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .dynamicTypeSize(...DynamicTypeSize.accessibility3)
            Text(store.text("Choose how it reads. You can change these later in Settings.",
                            "ဘယ်လိုပြမလဲ ရွေးပါ။ နောက်မှ ဆက်တင်မှာ ပြောင်းနိုင်ပါတယ်။"))
                .ppText(.body, color: PP.Color.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, PP.Space.screenText)
        .padding(.vertical, PP.Space.xxl)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: PP.Space.s) {
            MonoLabel(title).padding(.horizontal, 4).accessibilityAddTraits(.isHeader)
            content()
        }
    }

    /// Two tiles side by side, stacked when the text is very large.
    @ViewBuilder private func pair<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        if typeSize.isAccessibilitySize {
            VStack(spacing: PP.Space.m) { content() }
        } else {
            HStack(spacing: PP.Space.m) { content() }
        }
    }

    private func digitsTile(sample: String, title: String, myanmar: Bool) -> some View {
        ChoiceTile(isSelected: store.myanmarDigits == myanmar, minHeight: 88,
                   spokenLabel: "\(title), \(sample)") { store.myanmarDigits = myanmar } label: { selected in
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: sample)
                    .ppText(.sectionHeading, color: selected ? PP.Color.forest : PP.Color.ink, burmese: myanmar)
                    .lineLimit(1)
                Text(title)
                    .ppText(selected ? .secondaryMedium : .secondary, color: selected ? PP.Color.forest : PP.Color.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// A selectable tile: Mint with a Forest tick when chosen, white with an empty ring otherwise.
struct ChoiceTile<Label: View>: View {
    private let isSelected: Bool
    private let minHeight: CGFloat
    private let spokenLabel: String
    private let action: () -> Void
    private let label: (Bool) -> Label

    init(isSelected: Bool, minHeight: CGFloat, spokenLabel: String, action: @escaping () -> Void,
         @ViewBuilder label: @escaping (Bool) -> Label) {
        self.isSelected = isSelected
        self.minHeight = minHeight
        self.spokenLabel = spokenLabel
        self.action = action
        self.label = label
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: PP.Space.s) {
                label(isSelected).frame(maxWidth: .infinity, alignment: .leading)
                ChoiceMark(isSelected: isSelected)
            }
            .padding(.horizontal, PP.Space.l)
            .padding(.vertical, PP.Space.m)
            .frame(maxWidth: .infinity, minHeight: minHeight)
            .background(isSelected ? PP.Color.mint : PP.Color.card,
                        in: RoundedRectangle(cornerRadius: PP.Radius.cardSmall, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: PP.Radius.cardSmall, style: .continuous)
                    .strokeBorder(isSelected ? PP.Color.mint : PP.Color.line, lineWidth: 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: PP.Radius.cardSmall, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// The 24pt mark at the trailing edge of a choice: a Forest disc with a tick, or an empty ring.
struct ChoiceMark: View {
    let isSelected: Bool

    var body: some View {
        ZStack {
            if isSelected {
                Circle().fill(PP.Color.forest)
                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
            } else {
                Circle().strokeBorder(PP.Color.grabber, lineWidth: 1.5)
            }
        }
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }
}

#Preview { GetStartedScreen(onContinue: {}, onSkip: {}) }
