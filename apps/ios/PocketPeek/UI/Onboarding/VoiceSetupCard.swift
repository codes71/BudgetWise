import SwiftUI
import PocketPeekCore

/// The optional Burmese voice card of Get started.
///
/// The old onboarding opened the voice screen, whose first step was this download. The card keeps that step:
/// choosing it shows what is downloaded and how big it is, and nothing starts until the person picks Wi-Fi
/// or confirms mobile data. The download runs in the background (`store.voice`), so they can carry on.
struct VoiceSetupCard: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var voice: VoiceController
    @State private var expanded = false
    @State private var confirmCellular = false

    private var downloading: Bool { voice.transferredBytes != nil }
    private var signedIn: Bool { store.session != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                guard !voice.modelsReady, !downloading else { return }
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) { expanded.toggle() }
            } label: { summaryRow }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(title)
                .accessibilityValue(spokenState)
                .accessibilityAddTraits(voice.modelsReady ? .isSelected : [])
                .accessibilityIdentifier("onboarding-voice")
            if let bytes = voice.transferredBytes {
                PPDivider()
                progress(bytes)
            } else if !voice.modelsReady, expanded || failure != nil {
                PPDivider()
                setup
            }
        }
        .padding(.horizontal, PP.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .ppCardBackground(radius: PP.Radius.cardSmall)
        .confirmationDialog(store.text("Download 1.1 GB using mobile data?", "မိုဘိုင်းဒေတာနဲ့ 1.1 GB ဒေါင်းလုဒ်လုပ်မလား"),
                            isPresented: $confirmCellular, titleVisibility: .visible) {
            Button(store.text("Download with mobile data", "မိုဘိုင်းဒေတာဖြင့် ဒေါင်းလုဒ်မည်")) {
                voice.downloadModels(allowCellular: true)
            }
            Button(store.text("Cancel", "မလုပ်တော့ပါ"), role: .cancel) {}
        }
        #if DEBUG
        .onAppear {
            if store.isDesignLab, ProcessInfo.processInfo.arguments.contains("-onboarding-voice-open") { expanded = true }
        }
        #endif
    }

    private var title: String {
        voice.modelsReady ? store.text("Burmese voice entry is ready", "မြန်မာအသံ အဆင်သင့်ဖြစ်ပါပြီ")
                          : store.text("Set up Burmese voice entry", "မြန်မာအသံ ပြင်ဆင်မည်")
    }

    private var detail: String {
        if voice.modelsReady { return voice.downloadSizeText + store.text(" on this iPhone", " ဒီဖုန်းထဲတွင်") }
        return store.text("Say an entry instead of typing it.", "စာရိုက်မယ့်အစား အသံနဲ့ ပြောပြီး စာရင်းထည့်ပါ။")
    }

    private var failure: String? {
        if case .failed(let message) = voice.transfer, !voice.modelsReady { return message }
        return nil
    }

    private var spokenState: String {
        if voice.modelsReady { return detail }
        if downloading {
            return voice.verifyingModels ? store.text("Verifying model files", "မော်ဒယ်ဖိုင်များ စစ်ဆေးနေသည်")
                                         : store.text("Downloading voice models", "အသံမော်ဒယ်များ ဒေါင်းလုဒ်လုပ်နေသည်")
        }
        return detail
    }

    private var summaryRow: some View {
        HStack(spacing: PP.Space.m) {
            CategoryIconTile(systemImage: "mic")
            VStack(alignment: .leading, spacing: 0) {
                Text(title).ppText(.body).fixedSize(horizontal: false, vertical: true)
                Text(detail).ppText(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if downloading {
                ProgressView().tint(PP.Color.forest).frame(width: 24, height: 24)
            } else {
                ChoiceMark(isSelected: voice.modelsReady || expanded)
            }
        }
        .padding(.vertical, 14)
        .frame(minHeight: PP.Size.touch)
        .contentShape(Rectangle())
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: PP.Space.m) {
            Text(store.text("Download the speech models once to record Burmese entries. Audio stays on this iPhone.",
                            "မြန်မာလို အသံသွင်းဖို့ အသံမော်ဒယ်တွေကို တစ်ကြိမ် ဒေါင်းလုဒ်လုပ်ပါ။ အသံက ဒီ iPhone မှာပဲ ရှိပါမယ်။"))
                .ppText(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .firstTextBaseline, spacing: PP.Space.s) {
                Text(store.text("On-device models", "ဖုန်းထဲရှိ မော်ဒယ်များ")).ppText(.secondaryMedium)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(store.text("1.1 GB", "၁.၁ GB")).ppText(.secondaryStrong).lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            if let failure {
                Text(failure)
                    .ppText(.secondary, color: PP.Color.clay, burmese: failure.hasMyanmarScript ? true : nil)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 0) {
                SecondaryButton(store.text("Download on Wi-Fi", "Wi-Fi ဖြင့် ဒေါင်းလုဒ်မည်")) { voice.downloadModels() }
                    .accessibilityIdentifier("onboarding-voice-wifi")
                TextButton(store.text("Use mobile data…", "မိုဘိုင်းဒေတာ သုံးမည်…"), style: .secondaryMedium) {
                    confirmCellular = true
                }
                .frame(maxWidth: .infinity)
            }
            .disabled(!signedIn)
        }
        .padding(.top, PP.Space.m)
        .padding(.bottom, 6)
    }

    private func progress(_ bytes: Int64) -> some View {
        let total = VoiceModelStore.totalBytes
        let fraction = total > 0 ? Double(bytes) / Double(total) : 0
        let percent = fraction.formatted(.percent.precision(.fractionLength(0)).locale(store.displayLocale))
        let number = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1)).locale(store.displayLocale)
        let details = (Double(bytes) / 1_000_000).formatted(number) + " / "
            + (Double(total) / 1_000_000).formatted(number) + " MB · " + percent
        let heading = voice.verifyingModels ? store.text("Verifying model files", "မော်ဒယ်ဖိုင်များ စစ်ဆေးနေသည်")
                                            : store.text("Downloading voice models", "အသံမော်ဒယ်များ ဒေါင်းလုဒ်လုပ်နေသည်")
        return VStack(alignment: .leading, spacing: PP.Space.s) {
            VStack(alignment: .leading, spacing: 6) {
                Text(heading).ppText(.secondaryMedium).fixedSize(horizontal: false, vertical: true)
                ProgressBar(value: fraction).accessibilityHidden(true)
                Text(details).ppText(.caption, color: PP.Color.muted).monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(heading)
            .accessibilityValue(details)
            Text(store.text("The download continues when you leave this screen.",
                            "ဒီမျက်နှာပြင်မှ ထွက်လျှင်လည်း ဒေါင်းလုဒ် ဆက်လုပ်နေပါမယ်။"))
                .ppText(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextButton(store.text("Cancel download", "ဒေါင်းလုဒ် ရပ်မည်"), style: .secondaryMedium) { voice.cancelDownload() }
                .frame(maxWidth: .infinity)
        }
        .padding(.top, PP.Space.m)
        .padding(.bottom, 6)
    }
}
