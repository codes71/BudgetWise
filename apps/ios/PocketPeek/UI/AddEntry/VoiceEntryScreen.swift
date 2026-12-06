import AVFAudio
import SwiftUI
import UIKit
import PocketPeekCore

/// 12 Voice entry: record up to 20 seconds, read the words on this iPhone, then review the draft entries.
///
/// Speech models are downloaded once (`VoiceController`). The recognised words can be edited, sent for
/// interpretation after consent (`store.api.parseVoice`), or reviewed by hand. "Type instead" opens the manual editor.
struct VoiceEntryScreen: View {
    @EnvironmentObject private var store: AppStore

    var body: some View { VoiceEntryContent(voice: store.voice) }
}

private struct VoiceEntryContent: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.addEntryActions) private var flow
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @ObservedObject var voice: VoiceController

    private enum InputMode { case record, type }
    @State private var mode: InputMode = .record
    @State private var levels = Array(repeating: Float(0), count: VoiceWaveform.barCount)
    @State private var microphoneAccess = AVAudioApplication.shared.recordPermission
    @State private var askingPermission = false
    @State private var pendingRecording = false
    @State private var active = false
    @State private var recordingProblem: String?
    @State private var owner = ""
    @State private var draft = VoiceDraft()
    @State private var consented = false
    @State private var parsing = false
    @State private var parseRequest: UUID?
    @State private var error: String?
    @State private var answer: LocalVoiceAnswer?
    @State private var work: Task<Void, Never>?
    @State private var showCellular = false
    @State private var showRemove = false
    @State private var showDiscard = false
    @State private var showCancel = false
    @State private var showSharing = false
    @State private var loaded = false
    @State private var resultWords: [String]?
    @State private var startCount = 0
    @State private var stopCount = 0
    @FocusState private var wordsFocused: Bool

    private let forced = AddEntryForced.state(for: "voice")

    // MARK: State (the controller, or a state the debug gallery forced)

    private var recordingState: VoiceState {
        switch forced {
        case "recording": return .recording
        case "transcribing": return .transcribing
        default: return voice.state
        }
    }

    private var transferredBytes: Int64? {
        switch forced {
        case "downloading": return VoiceModelStore.totalBytes * 42 / 100
        case "verifying": return VoiceModelStore.totalBytes
        case .some: return nil
        case nil: return voice.transferredBytes
        }
    }

    private var verifying: Bool { forced == nil ? voice.verifyingModels : forced == "verifying" }

    private var downloadFailure: String? {
        if forced == "failed" { return VoiceFailure.downloadFailed.localizedDescription }
        if forced == nil, case .failed(let message) = voice.transfer { return message }
        return nil
    }

    private var elapsed: Double { forced == "recording" ? 7 : voice.elapsed }
    private var micDenied: Bool { forced == "denied" || (forced == nil && microphoneAccess == .denied) }
    private var busy: Bool { parsing || recordingState == .transcribing }
    private var words: [String] { draft.words }
    private var hasDraft: Bool { !words.isEmpty || draft.result != nil }
    private var sameOwner: Bool { !owner.isEmpty && store.session?.user.id == owner }

    private var hasModels: Bool {
        #if DEBUG
        if usingDemoRecording { return true }
        if let forced { return !["setup", "downloading", "verifying", "failed"].contains(forced) }
        #endif
        return voice.modelsReady
    }

    #if DEBUG
    private var usingDemoRecording: Bool {
        store.isDemo && ProcessInfo.processInfo.arguments.contains("-voice-parity-fixture") && owner == "local-demo"
    }
    #endif

    private var needsSetup: Bool { mode == .record && !hasModels }
    private var hasParsedEntries: Bool { draft.result?.intent == "add" && draft.result?.entries.isEmpty == false }
    private var tooLong: Bool { words.contains { $0.utf16.count > 500 } }

    var body: some View {
        ZStack {
            if !loaded {
                ProgressView().tint(PP.Color.forest).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .ppSheetNavBar(title, cancelTitle: store.text("Cancel", "မလုပ်တော့ပါ"), onCancel: close)
            } else if mode == .type, hasParsedEntries, let result = draft.result {
                ReviewDraftContent(original: result.entries, source: .voice, owner: owner,
                                   transcript: Finance.apiPrefix(result.heard.isEmpty ? words.joined(separator: "\n") : result.heard, maxUTF16: 2000),
                                   onSaved: { close() }, onRecordAgain: recordAgain, onDiscard: discard)
            } else {
                capture
            }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: startCount)
        .sensoryFeedback(.success, trigger: stopCount)
        .onChange(of: voice.elapsed) { _, _ in
            guard voice.state == .recording else { return }
            levels = Array(levels.dropFirst()) + [min(1, max(0, voice.level))]
        }
        .onChange(of: voice.state) { _, state in
            if state == .recording { startCount += 1 } else { levels = Array(repeating: 0, count: VoiceWaveform.barCount) }
        }
        .onAppear {
            active = true
            if !loaded {
                load()
                pendingRecording = forced == nil && !hasDraft
            }
            startIfRequested()
        }
        .onChange(of: voice.modelsReady) { _, ready in
            if ready {
                if hasDraft, hasModels, !pendingRecording { mode = .type }
                startIfRequested()
            }
        }
        .onChange(of: draft.transcripts) { _, value in
            if resultWords != value { draft.result = nil; answer = nil; resultWords = nil }
            persist()
        }
        .onChange(of: store.transactions) { _, _ in
            if let question = draft.result?.question {
                answer = store.answerVoiceQuestion(question, owner: owner, stale: (answer?.stale ?? true) || store.pendingCount > 0)
            }
        }
        .onChange(of: store.session?.user.id) { _, _ in work?.cancel(); voice.cancel(); close() }
        .onChange(of: store.cloudVoice) { _, enabled in if !enabled { work?.cancel(); parsing = false } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                microphoneAccess = AVAudioApplication.shared.recordPermission
                startIfRequested()
            } else if phase == .background {
                pendingRecording = false
                work?.cancel(); voice.cancel(); parsing = false
            }
        }
        .onDisappear { active = false; pendingRecording = false; work?.cancel(); voice.cancel(); parsing = false }
        .confirmationDialog(store.text("Download 1.1 GB using mobile data?", "မိုဘိုင်းဒေတာနဲ့ 1.1 GB ဒေါင်းလုဒ်လုပ်မလား"), isPresented: $showCellular, titleVisibility: .visible) {
            Button(store.text("Download with mobile data", "မိုဘိုင်းဒေတာဖြင့် ဒေါင်းလုဒ်မည်")) { voice.downloadModels(allowCellular: true) }
        }
        .confirmationDialog(store.text("Remove the downloaded voice models?", "ဒေါင်းလုဒ်ထားသော အသံမော်ဒယ်တွေ ဖယ်မလား"), isPresented: $showRemove, titleVisibility: .visible) {
            Button(store.text("Remove models", "မော်ဒယ်များ ဖယ်မည်"), role: .destructive) { Task { await voice.removeModels() } }
        }
        .confirmationDialog(store.text("Discard these words and review?", "ဒီစာသားနဲ့ စစ်ဆေးမှုကို ဖျက်မလား"), isPresented: $showDiscard, titleVisibility: .visible) {
            Button(store.text("Discard draft", "မူကြမ်းဖျက်မည်"), role: .destructive, action: discard)
        }
        .confirmationDialog(store.text("Discard this draft?", "ဒီမူကြမ်းကို ဖျက်မလား"), isPresented: $showCancel, titleVisibility: .visible) {
            Button(store.text("Keep draft for later", "မူကြမ်းကို နောက်မှဆက်ရေးမည်")) { close() }
            Button(store.text("Discard draft", "မူကြမ်းဖျက်မည်"), role: .destructive) { discard(); close() }
            Button(store.text("Keep editing", "ဆက်ပြင်မည်"), role: .cancel) {}
        }
    }

    private var title: String { store.text("Voice entry", "အသံဖြင့်ထည့်မည်") }

    // MARK: Capture

    private var capture: some View {
        ScrollView {
            VStack(spacing: PP.Space.xl) {
                if needsSetup {
                    setup
                } else if mode == .record {
                    recorder
                } else {
                    typed
                }
            }
            .padding(.horizontal, PP.Space.screen)
            .padding(.top, PP.Space.xxl)
            .padding(.bottom, PP.Space.l)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) { actions }
        .ppSheetNavBar(title, cancelTitle: store.text("Cancel", "မလုပ်တော့ပါ"), onCancel: cancel) {
            VoiceLanguageSwitch(language: $store.language)
        }
        .interactiveDismissDisabled(hasDraft || recordingState == .recording || busy)
    }

    private func centred(_ label: String?, heading: String? = nil, detail: String? = nil) -> some View {
        VStack(spacing: PP.Space.m) {
            if let label { MonoLabel(label) }
            if let heading {
                Text(heading)
                    .ppText(.sectionHeading)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            if let detail {
                Text(detail).ppText(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, PP.Space.l)
        .frame(maxWidth: .infinity)
    }

    // MARK: Setup

    @ViewBuilder private var setup: some View {
        centred(store.text("Set up", "ပြင်ဆင်မှု"),
                heading: store.text("Set up Burmese voice", "မြန်မာအသံ ပြင်ဆင်မည်"),
                detail: store.text("Download the speech models once to record Burmese entries. Audio stays on this iPhone.",
                                   "မြန်မာလို အသံသွင်းဖို့ အသံမော်ဒယ်တွေကို တစ်ကြိမ် ဒေါင်းလုဒ်လုပ်ပါ။ အသံက ဒီ iPhone မှာပဲ ရှိပါမယ်။"))
        if let bytes = transferredBytes {
            PPCard(verticalPadding: PP.Space.l) { VoiceDownloadProgress(receivedBytes: bytes, verifying: verifying) }
            Text(store.text("The download continues when you leave this screen.", "ဒီမျက်နှာပြင်မှ ထွက်လျှင်လည်း ဒေါင်းလုဒ် ဆက်လုပ်နေပါမယ်။"))
                .ppText(.secondary).multilineTextAlignment(.center).padding(.horizontal, PP.Space.l)
        } else {
            PPCard {
                HStack(spacing: 12) {
                    CategoryIconTile(systemImage: "waveform", highlighted: true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.text("On-device models", "ဖုန်းထဲရှိ မော်ဒယ်များ")).ppText(.bodyMedium)
                        Text(store.text("Burmese speech recognition", "မြန်မာအသံ ဖတ်ရှုခြင်း")).ppText(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(store.text("1.1 GB", "၁.၁ GB")).ppText(.bodyStrong).fixedSize()
                }
                .padding(.vertical, 10)
                .frame(minHeight: PP.Size.entryRow)
                .accessibilityElement(children: .combine)
            }
        }
        if let downloadFailure { Banner(.error, message: downloadFailure) }
    }

    // MARK: Recorder

    @ViewBuilder private var recorder: some View {
        switch recordingState {
        case .transcribing:
            centred(store.text("Recognizing", "ဖတ်နေသည်"))
            VoiceWaveform(levels: nil).opacity(0.45)
            HStack(spacing: 10) {
                ProgressView().tint(PP.Color.forest)
                Text(store.text("Recognizing speech…", "အသံစာသား ဖတ်နေသည်…")).ppText(.sectionHeading)
            }
            .accessibilityElement(children: .combine)
        case .recording:
            centred(store.text("Listening", "နားထောင်နေသည်"))
            VoiceWaveform(levels: forced == "recording" ? VoiceWaveform.sample : levels)
            let seconds = Int64(min(elapsed, Double(voice.maximumRecordingSeconds)))
            let style = Duration.TimeFormatStyle(pattern: .minuteSecond).locale(store.displayLocale)
            Text(Duration.seconds(seconds).formatted(style) + " / " + Duration.seconds(voice.maximumRecordingSeconds).formatted(style))
                .ppText(.sectionHeading, burmese: store.myanmarDigits ? true : nil)
                .monospacedDigit()
                .accessibilityLabel(store.text("Recording", "အသံသွင်းနေသည်"))
                .accessibilityValue(Duration.seconds(seconds).formatted(style))
            Text(store.text("Speech is processed on this iPhone.", "အသံကို ဒီ iPhone ထဲမှာပဲ ဖတ်ပါတယ်။"))
                .ppText(.secondary).multilineTextAlignment(.center)
        default:
            if micDenied {
                centred(store.text("Microphone off", "မိုက်ခရိုဖုန်း ပိတ်ထားသည်"),
                        heading: store.text("Microphone access is off", "မိုက်ခရိုဖုန်း ခွင့်ပြုချက် ပိတ်ထားသည်"),
                        detail: store.text("Allow microphone access in Settings to record, or switch to Text.",
                                           "အသံသွင်းရန် ဆက်တင်တွင် မိုက်ခရိုဖုန်းကို ခွင့်ပြုပါ။ စာသားကိုလည်း ရွေးနိုင်ပါတယ်။"))
            } else {
                centred(store.text("Ready", "အသင့်ဖြစ်ပါပြီ"))
                VoiceWaveform(levels: nil).opacity(0.45)
                centred(nil, heading: store.text("Record an entry", "အသံသွင်းပြီး စာရင်းထည့်ပါ"),
                        detail: store.text("Record up to 20 seconds. Both speech models run on your iPhone. You can edit the recognized words.",
                                           "စက္ကန့် ၂၀ အထိ အသံသွင်းနိုင်ပါတယ်။ အသံမော်ဒယ်နှစ်ခုလုံးက ဒီ iPhone မှာ အလုပ်လုပ်ပါတယ်။ အသံမှရသော စာသားကို ပြင်ဆင်နိုင်ပါတယ်။"))
            }
        }
        if let recordingProblem {
            Banner(.error, message: recordingProblem, onDismiss: { self.recordingProblem = nil })
        } else if forced == nil, case .failed(let message) = voice.state {
            Banner(.error, message: message)
        }
    }

    // MARK: Words

    private var typedLabel: String {
        if parsing { return store.text("Reading words", "စာသားဖတ်နေသည်") }
        if answer != nil { return store.text("Your spending", "သင့်အသုံးစရိတ်") }
        if draft.result?.intent == "other" { return store.text("Try different words", "စာသားပြောင်းကြည့်ပါ") }
        return draft.transcripts.count > 1 ? store.text("Check your words", "သင့်စာသားစစ်ပါ") : store.text("Your words", "သင့်စာသား")
    }

    @ViewBuilder private var typed: some View {
        centred(typedLabel)
        VoiceWaveform(levels: nil, height: 48).opacity(0.45)
        wordsSection
        if draft.result?.intent == "other" {
            Banner(.notice, message: store.text("No entry or spending question was found. Change the words or add an entry manually.",
                                                "စာရင်း သို့မဟုတ် အသုံးစရိတ်မေးခွန်း မတွေ့ပါ။ စာသားပြောင်းပါ သို့မဟုတ် ကိုယ်တိုင်ထည့်ပါ။"))
        }
        if let answer { VoiceAnswerCard(answer: answer) }
        interpretation
        if let error { Banner(.error, message: error, onDismiss: { self.error = nil }) }
    }

    private var wordsSection: some View {
        VStack(spacing: PP.Space.m) {
            ForEach(draft.transcripts.indices, id: \.self) { index in
                let text = draft.transcripts[index]
                VStack(alignment: .leading, spacing: 6) {
                    if draft.transcripts.count > 1 {
                        MonoLabel(store.text(index == 0 ? "First reading" : "Second reading", index == 0 ? "ပထမ ဖတ်ဆိုချက်" : "ဒုတိယ ဖတ်ဆိုချက်"))
                    }
                    TextField(store.text("Type or edit your words", "စာသား ရိုက်ထည့်ပါ သို့မဟုတ် ပြင်ဆင်ပါ"),
                              text: $draft.transcripts[index], axis: .vertical)
                        .lineLimit(1...8)
                        .ppFieldText(draft.transcripts.count > 1 ? .body : .sectionHeading, burmese: text.hasMyanmarScript ? true : nil)
                        .multilineTextAlignment(draft.transcripts.count > 1 ? .leading : .center)
                        .focused($wordsFocused)
                        .accessibilityLabel(store.text("Words to interpret", "အဓိပ္ပာယ်ဖတ်မည့် စာသား"))
                        .accessibilityIdentifier("voice-heard")
                        .disabled(parsing || recordingState == .recording || recordingState == .transcribing)
                    if text.utf16.count > 500 {
                        Text(store.text("Shorten this reading before sending it.", "မပို့မီ ဒီစာသားကို အနည်းငယ်တိုပေးပါ။"))
                            .ppText(.caption, color: PP.Color.clay)
                    }
                }
                .padding(PP.Space.card)
                .frame(maxWidth: .infinity, alignment: .leading)
                .ppCardBackground()
            }
            Text(store.text("For example, “ဒီနေ့ ကော်ဖီ သုံးထောင်”.", "ဥပမာ၊ “ဒီနေ့ ကော်ဖီ သုံးထောင်”။"))
                .ppText(.secondary, burmese: true)
                .multilineTextAlignment(.center)
        }
    }

    @ViewBuilder private var interpretation: some View {
        if !store.cloudVoice {
            Banner(.notice, message: store.text("Cloud voice parsing is off. Enable it in Settings to interpret words, or add an entry manually.",
                                                "Cloud ဖြင့် စာသားဖတ်ခြင်း ပိတ်ထားပါတယ်။ ဆက်တင်မှာ ဖွင့်ပါ သို့မဟုတ် စာရင်းကို ကိုယ်တိုင်ထည့်ပါ။"))
        } else if !consented {
            VStack(alignment: .leading, spacing: PP.Space.s) {
                HStack(spacing: 8) {
                    Image(systemName: "lock.shield").foregroundStyle(PP.Color.forest).accessibilityHidden(true)
                    Text(store.text("Before sending words", "စာသားမပို့ခင်")).ppText(.bodyStrong)
                }
                .accessibilityAddTraits(.isHeader)
                Text(store.text("When available, recognized words, spending details and category names go to Pocket Peek and OpenAI or Anthropic to make draft entries or understand a spending question. Audio stays on your phone. After you finish a recording, its words will be sent automatically. Providers may retain inputs and outputs for safety or legal reasons, normally up to 30 days with exceptions.",
                                "အသံမှရသော စာသား၊ အသုံးစရိတ်အသေးစိတ်နဲ့ အမျိုးအစားအမည်တွေကို Pocket Peek နဲ့ OpenAI သို့မဟုတ် Anthropic ထံပို့ပြီး မူကြမ်းစာရင်းနဲ့ မေးခွန်းအဓိပ္ပာယ်ကို ဖတ်ပါတယ်။ အသံက သင့်ဖုန်းမှာပဲ ရှိပါတယ်။ အသံသွင်းပြီးလျှင် စာသားကို အလိုအလျောက် ပို့ပါမယ်။ လုံခြုံရေး သို့မဟုတ် ဥပဒေအကြောင်းကြောင့် ပံ့ပိုးသူတွေက စာသားတွေကို ပုံမှန်အားဖြင့် ရက် ၃၀ အထိ ထိန်းသိမ်းနိုင်ပြီး ခြွင်းချက်များ ရှိနိုင်ပါတယ်။"))
                    .ppText(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(PP.Space.card)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(PP.Color.mintSoft, in: RoundedRectangle(cornerRadius: PP.Radius.cardSmall, style: .continuous))
        } else if parsing {
            VStack(spacing: PP.Space.s) {
                HStack(spacing: 10) {
                    ProgressView().tint(PP.Color.forest)
                    Text(store.text("Reading words…", "စာသားဖတ်နေသည်…")).ppText(.bodyStrong)
                }
                Text(store.text("This may take about a minute.", "တစ်မိနစ်ခန့် ကြာနိုင်ပါတယ်။")).ppText(.secondary)
            }
            .accessibilityElement(children: .combine)
        } else {
            PPCard {
                Button { showSharing.toggle() } label: {
                    HStack(spacing: 12) {
                        Text(store.text("Data sharing", "အချက်အလက် မျှဝေခြင်း")).ppText(.bodyMedium, color: PP.Color.forest)
                        Spacer(minLength: 8)
                        Image(systemName: showSharing ? "chevron.up" : "chevron.down").font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(PP.Color.muted).accessibilityHidden(true)
                    }
                    .frame(maxWidth: .infinity, minHeight: PP.Size.labeledRow)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if showSharing {
                    Text(store.text("Words and category names go to Pocket Peek and Anthropic or OpenAI. Audio stays here.",
                                    "စကားလုံးနဲ့ အမျိုးအစားအမည်တွေကို Pocket Peek နဲ့ Anthropic သို့မဟုတ် OpenAI ထံပို့ပါတယ်။ အသံက ဒီမှာပဲ ရှိပါတယ်။"))
                        .ppText(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    TextButton(store.text("Withdraw consent", "ခွင့်ပြုချက် ပြန်ရုပ်မည်")) {
                        guard sameOwner else { return }
                        work?.cancel(); parsing = false
                        store.setConsent("voice", owner: owner, allowed: false)
                        consented = false
                    }
                    .tint(PP.Color.clay)
                }
            }
        }
    }

    // MARK: Actions

    private var actions: some View {
        VStack(spacing: PP.Space.xs) {
            if needsSetup {
                if transferredBytes != nil {
                    SecondaryButton(store.text("Cancel download", "ဒေါင်းလုဒ် ရပ်မည်")) { voice.cancelDownload() }
                } else {
                    PrimaryButton(store.text("Download on Wi-Fi", "Wi-Fi ဖြင့် ဒေါင်းလုဒ်မည်")) { voice.downloadModels() }
                        .disabled(!sameOwner)
                    SecondaryButton(store.text("Use mobile data…", "မိုဘိုင်းဒေတာ သုံးမည်…")) { showCellular = true }
                        .disabled(!sameOwner)
                        .padding(.top, PP.Space.xs)
                }
                tertiary(hasDraft ? store.text("Continue draft", "မူကြမ်းဆက်ရေးမည်") : store.text("Type instead", "စာသားရိုက်ထည့်မည်")) {
                    if hasDraft {
                        pendingRecording = false
                        mode = .type
                    } else {
                        typeInstead()
                    }
                }
            } else if mode == .record {
                recordActions
                if hasParsedEntries, !busy {
                    TextButton(store.text("Back to review", "စစ်ဆေးမှုသို့ ပြန်သွားမည်")) {
                        pendingRecording = false
                        work?.cancel()
                        voice.cancel()
                        mode = .type
                    }
                }
                tertiary(store.text("Type instead", "စာသားရိုက်ထည့်မည်"), action: typeInstead)
                    .disabled(recordingState == .transcribing)
            } else {
                textActions
            }
        }
        .padding(.horizontal, PP.Space.screen)
        .padding(.top, PP.Space.m)
        .padding(.bottom, PP.Space.s)
        .frame(maxWidth: .infinity)
        .background(PP.Color.paper)
    }

    /// The quiet last row: a text button, with the voice options menu beside it when there is something to manage.
    private func tertiary(_ title: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: PP.Space.l) {
            TextButton(title, action: action).fixedSize()
            if !needsSetup, hasDraft || voice.modelsReady {
                Menu {
                    Button(store.text("Discard draft", "မူကြမ်းဖျက်မည်"), role: .destructive) { showDiscard = true }
                        .disabled(!hasDraft)
                    if voice.modelsReady {
                        Button(store.text("Remove voice models", "အသံမော်ဒယ်များ ဖယ်မည်"), role: .destructive) { showRemove = true }
                            .disabled(busy || recordingState == .recording)
                    }
                } label: {
                    Text(store.text("Options", "ရွေးချယ်စရာများ"))
                        .ppText(.bodyMedium, color: PP.Color.forest)
                        .frame(minHeight: PP.Size.touch)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(store.text("Voice options", "အသံဆိုင်ရာ ရွေးချယ်စရာများ"))
            }
        }
        .frame(minHeight: 48)
    }

    @ViewBuilder private var recordActions: some View {
        if recordingState == .transcribing {
            SecondaryButton(store.text("Cancel recognition", "အသံဖတ်ခြင်း ရပ်မည်")) { work?.cancel(); voice.cancel() }
        } else if micDenied {
            PrimaryButton(store.text("Open iPhone Settings", "iPhone ဆက်တင် ဖွင့်မည်")) {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
        } else {
            PrimaryButton(recordingState == .recording ? finishLabel : store.text("Start recording", "အသံစသွင်းမည်"), action: recordAction)
                .disabled(!sameOwner || busy || askingPermission)
                .accessibilityIdentifier(recordingState == .recording ? "voice-stop" : "voice-start")
        }
    }

    @ViewBuilder private var textActions: some View {
        if parsing {
            SecondaryButton(store.text("Cancel interpretation", "စာသားဖတ်ခြင်းကို ရပ်မည်")) { work?.cancel(); parsing = false }
        } else if draft.result == nil, store.cloudVoice, !consented {
            PrimaryButton(store.text("Allow and interpret words", "ခွင့်ပြုပြီး စာသားဖတ်မည်")) {
                guard sameOwner else { return }
                store.setConsent("voice", owner: owner, allowed: true)
                consented = true
                parse()
            }
            .disabled(!sameOwner || words.isEmpty || tooLong)
        } else if draft.result == nil, store.cloudVoice {
            PrimaryButton(store.text("Send words to AI", "စာသားကို AI ထံပို့မည်"), action: parse)
                .disabled(!sameOwner || busy || words.isEmpty || tooLong)
                .accessibilityIdentifier("voice-parse")
        }
        if !parsing && draft.result == nil || draft.result?.intent == "other" {
            SecondaryButton(store.text("Enter details myself", "အသေးစိတ် ကိုယ်တိုင်ထည့်မည်"), action: makeLocalEntry)
                .padding(.top, PP.Space.xs)
        }
        if hasModels, !parsing {
            tertiary(store.text("Record again", "အသံပြန်သွင်းမည်")) {
                wordsFocused = false
                error = nil
                mode = .record
            }
        } else if !parsing {
            tertiary(store.text("Voice setup", "အသံပြင်ဆင်မှု")) { wordsFocused = false; mode = .record }
        }
    }

    private var finishLabel: String {
        consented && store.cloudVoice ? store.text("Finish and send words to AI", "ရပ်ပြီး စာသားကို AI ထံပို့မည်")
                                      : store.text("Done", "ပြီးပါပြီ")
    }

    // MARK: Behaviour

    private func cancel() {
        wordsFocused = false
        if hasDraft, forced == nil { showCancel = true } else { close() }
    }

    private func close() {
        work?.cancel()
        voice.cancel()
        if let close = flow.close { close() } else { dismiss() }
    }

    private func discard() {
        guard sameOwner else { return }
        work?.cancel()
        voice.cancel()
        draft = VoiceDraft()
        resultWords = nil
        answer = nil
        error = nil
        recordingProblem = nil
        mode = .record
        guard forced == nil else { return }
        store.clearDraft(owner: owner, key: "voice")
        store.clearDraft(owner: owner, key: "voice-review")
    }

    private func recordAction() {
        #if DEBUG
        if usingDemoRecording {
            if voice.state == .recording {
                voice.setDemoListening(false)
                let heard = "Coffee 3000 kyat"
                let entry = DraftEntry(type: .expense, amount: 3000, category: "Food", description: "Coffee", date: Finance.date())
                acceptRecording([heard], result: VoiceResult(intent: "add", heard: heard, entries: [entry]))
            } else {
                voice.setDemoListening(true)
            }
            return
        }
        #endif
        if voice.state == .recording {
            work?.cancel()
            work = Task {
                do {
                    let transcripts = try await voice.stopAndTranscribe()
                    try Task.checkCancellation()
                    guard sameOwner else { return }
                    stopCount += 1
                    acceptRecording(transcripts)
                } catch is CancellationError {
                } catch { if sameOwner && !Task.isCancelled { recordingProblem = error.localizedDescription } }
            }
        } else if microphoneAccess == .undetermined {
            pendingRecording = true
            requestMicrophone()
        } else {
            recordingProblem = nil
            work?.cancel()
            work = Task {
                do { try await voice.startRecording() }
                catch is CancellationError { }
                catch { if sameOwner && !Task.isCancelled { recordingProblem = error.localizedDescription } }
            }
        }
    }

    private func recordAgain() {
        wordsFocused = false
        error = nil
        recordingProblem = nil
        mode = .record
        pendingRecording = true
        startIfRequested()
    }

    private func acceptRecording(_ transcripts: [String], result: VoiceResult? = nil) {
        guard sameOwner else { return }
        guard transcripts.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            recordingProblem = store.text("No words were recognized. Try recording again.", "စကားလုံး မဖတ်နိုင်ပါ။ ထပ်မံ အသံသွင်းပါ။")
            return
        }
        if forced == nil { store.clearDraft(owner: owner, key: "voice-review") }
        draft = VoiceDraft(transcripts: transcripts, result: result)
        resultWords = result == nil ? nil : draft.transcripts
        mode = .type
        recordingProblem = nil
        persist()
        guard result == nil, !words.isEmpty else { return }
        if !store.cloudVoice { makeLocalEntry() }
        else if consented, !store.isDemo { parse() }
    }

    private func typeInstead() {
        guard sameOwner, let switchTo = flow.switchTo else { return }
        pendingRecording = false
        work?.cancel()
        voice.cancel()
        switchTo(.manual)
    }

    /// Turn recognised words into a draft entry for manual review.
    private func makeLocalEntry() {
        guard sameOwner else { return }
        wordsFocused = false
        draft.makeLocalEntry()
        resultWords = draft.transcripts
        mode = .type
        persist()
    }

    private func startIfRequested() {
        guard active, pendingRecording, scenePhase == .active, sameOwner,
              mode == .record, hasModels, voice.state != .recording, !askingPermission else { return }
        #if DEBUG
        if usingDemoRecording {
            pendingRecording = false
            voice.setDemoListening(true)
            return
        }
        #endif
        switch microphoneAccess {
        case .undetermined: requestMicrophone()
        case .granted:
            pendingRecording = false
            recordAction()
        default: pendingRecording = false
        }
    }

    private func requestMicrophone() {
        guard sameOwner, !busy, !askingPermission else { return }
        let requestingOwner = owner
        askingPermission = true
        AVAudioApplication.requestRecordPermission { allowed in
            Task { @MainActor in
                guard sameOwner, owner == requestingOwner else { return }
                askingPermission = false
                microphoneAccess = allowed ? .granted : .denied
                if !allowed { pendingRecording = false }
                startIfRequested()
            }
        }
    }

    private func load() {
        guard !loaded, let id = store.session?.user.id else { return }
        owner = id
        loaded = true
        consented = store.consent("voice", owner: id)
        #if DEBUG
        if let forced {
            applyForced(forced)
            return
        }
        #endif
        draft = store.loadDraft(VoiceDraft.self, owner: id, key: "voice") ?? VoiceDraft()
        if draft.transcripts.isEmpty { draft.transcripts = [""] }
        if hasDraft, hasModels { mode = .type }
        resultWords = draft.result == nil ? nil : draft.transcripts
        if let question = draft.result?.question { answer = store.answerVoiceQuestion(question, owner: owner, stale: true) }
    }

    #if DEBUG
    private func applyForced(_ state: String) {
        let words = AddEntryDebug.voiceWords
        switch state {
        case "words":
            draft = VoiceDraft(transcripts: [words]); consented = false; mode = .type
        case "consented":
            draft = VoiceDraft(transcripts: [words]); consented = true; mode = .type
        case "parsing":
            draft = VoiceDraft(transcripts: [words]); consented = true; parsing = true; mode = .type
        case "readings":
            let long = Finance.apiPrefix(String(repeating: "ဒီနေ့ မနက်စာအတွက် မုန့်ဟင်းခါး နှစ်ပွဲ လေးထောင် ပေးခဲ့တယ် ", count: 12), maxUTF16: 520)
            draft = VoiceDraft(transcripts: [words, long]); consented = true; mode = .type
        case "other":
            draft = VoiceDraft(transcripts: ["hello"], result: VoiceResult(intent: "other", heard: "hello")); consented = true; mode = .type
        case "answer":
            let month = Finance.month()
            let question = VoiceQuestion(metric: "total", from: month + "-01", to: Finance.date())
            draft = VoiceDraft(transcripts: ["ဒီလ ဘယ်လောက်သုံးပြီးပြီလဲ"], result: VoiceResult(intent: "question", heard: "", question: question))
            consented = true; mode = .type
            answer = store.answerVoiceQuestion(question, owner: owner, stale: true)
        case "problem":
            recordingProblem = VoiceFailure.noSpeech.localizedDescription
        default:
            break
        }
        resultWords = draft.result == nil ? nil : draft.transcripts
    }
    #endif

    private func persist() {
        guard loaded, sameOwner, forced == nil else { return }
        if words.isEmpty && draft.result == nil {
            store.clearDraft(owner: owner, key: "voice")
        } else {
            store.saveDraft(draft, owner: owner, key: "voice")
        }
    }

    private func parse() {
        guard !store.isDemo else {
            error = store.text("Sign in to interpret words with AI. Demo mode makes no server calls.", "AI နဲ့ စကားလုံးဖတ်ရန် သင့်အကောင့်နဲ့ ဝင်ပါ။ ဒီမိုက ဆာဗာကို မခေါ်ပါ။")
            return
        }
        guard sameOwner, !busy, store.cloudVoice, consented, let grant = store.session else { return }
        wordsFocused = false
        let requestOwner = owner
        let transcripts = words
        let requestID = UUID()
        parseRequest = requestID
        error = nil; answer = nil; draft.result = nil; parsing = true
        persist()
        work?.cancel()
        work = Task {
            defer {
                if parseRequest == requestID { parsing = false; parseRequest = nil }
            }
            do {
                let result = try await store.api.parseVoice(token: grant.token, transcripts: transcripts)
                try Task.checkCancellation()
                guard sameOwner, owner == requestOwner, store.cloudVoice, consented else { return }
                draft.result = result
                resultWords = draft.transcripts
                persist()
                if let question = result.question, result.intent == "question" {
                    var stale = false
                    do { try await store.refreshRequired() } catch { stale = true }
                    try Task.checkCancellation()
                    guard sameOwner, owner == requestOwner else { return }
                    answer = store.answerVoiceQuestion(question, owner: owner, stale: stale)
                }
            } catch is CancellationError {
            } catch { if !Task.isCancelled, sameOwner, owner == requestOwner { self.error = error.localizedDescription } }
        }
    }
}

// MARK: Pieces

/// The EN | မြန် switch in the nav bar. It changes the app language; speech recognition itself is Burmese.
private struct VoiceLanguageSwitch: View {
    @Binding var language: String

    var body: some View {
        HStack(spacing: 0) {
            segment("EN", value: "en", label: "English")
            segment("မြန်", value: "my", label: "မြန်မာ")
        }
        .padding(.horizontal, 3)
        .background { Capsule().fill(PP.Color.paperDeep).padding(.vertical, 4) }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func segment(_ title: String, value: String, label: String) -> some View {
        let selected = language == value
        return Button { language = value } label: {
            Text(title)
                .ppText(.secondaryStrong, color: selected ? .white : PP.Color.muted, burmese: value == "my")
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(minWidth: 40, minHeight: 30)
                .background(selected ? PP.Color.forest : .clear, in: Capsule())
                // 30pt drawn, 44pt tall to tap.
                .frame(height: PP.Size.touch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The 24-bar waveform: live microphone levels while recording, a resting shape otherwise.
struct VoiceWaveform: View {
    static let barCount = 24
    /// A fixed shape for previews and the debug gallery.
    static let sample: [Float] = (0..<barCount).map { index in
        Float(0.18 + 0.8 * abs(sin(Double(index) * 0.55) * cos(Double(index) * 0.21)))
    }

    /// Levels from 0 to 1, oldest first. `nil` draws the resting shape.
    let levels: [Float]?
    var height: CGFloat = 72

    var body: some View {
        HStack(alignment: .center, spacing: 5) {
            ForEach(0..<Self.barCount, id: \.self) { index in
                let level = CGFloat(min(1, max(0, value(at: index))))
                Capsule()
                    .fill(abs(Double(index) - Double(Self.barCount - 1) / 2) < 6 ? PP.Color.forest : PP.Color.sage)
                    .frame(width: 4, height: max(6, level * height))
            }
        }
        .frame(height: height)
        .animation(.linear(duration: 0.08), value: levels)
        .accessibilityHidden(true)
    }

    private func value(at index: Int) -> Float {
        guard let levels else { return Self.sample[index] * 0.7 }
        let offset = levels.count - Self.barCount + index
        return levels.indices.contains(offset) ? levels[offset] : 0
    }
}

/// Download progress of the speech models: a bar, megabytes and percent.
private struct VoiceDownloadProgress: View {
    @EnvironmentObject private var store: AppStore
    let receivedBytes: Int64
    let verifying: Bool

    var body: some View {
        let total = VoiceModelStore.totalBytes
        let fraction = total > 0 ? min(1, max(0, Double(receivedBytes) / Double(total))) : 0
        let percent = fraction.formatted(.percent.precision(.fractionLength(0)).locale(store.displayLocale))
        let number = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1)).locale(store.displayLocale)
        let details = (Double(receivedBytes) / 1_000_000).formatted(number) + " / " + (Double(total) / 1_000_000).formatted(number) + " MB · " + percent
        let title = verifying ? store.text("Verifying model files", "မော်ဒယ်ဖိုင်များ စစ်ဆေးနေသည်")
                              : store.text("Downloading voice models", "အသံမော်ဒယ်များ ဒေါင်းလုဒ်လုပ်နေသည်")
        VStack(alignment: .leading, spacing: PP.Space.s) {
            HStack(spacing: 10) {
                if verifying { ProgressView().tint(PP.Color.forest) }
                Text(title).ppText(.bodyStrong)
            }
            ProgressBar(value: fraction, over: false)
            Text(details).ppText(.secondary, burmese: store.myanmarDigits ? true : nil).monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(details)
    }
}

/// The answer to a spending question, worked out from the saved ledger.
private struct VoiceAnswerCard: View {
    @EnvironmentObject private var store: AppStore
    let answer: LocalVoiceAnswer

    var body: some View {
        let overCount = answer.categories.filter(\.over).count
        PPCard(verticalPadding: PP.Space.l) {
            MonoLabel(store.text("From your saved spending", "သိမ်းထားသော အသုံးစရိတ်မှ"))
            Text(EntryDates.medium(answer.from, locale: store.displayLocale) + " → " + EntryDates.medium(answer.to, locale: store.displayLocale))
                .ppText(.secondary)
                .padding(.top, 2)
            if answer.stale {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "wifi.slash").font(.system(size: 13)).foregroundStyle(PP.Color.muted).accessibilityHidden(true)
                    Text(store.text("Using the saved ledger. Could not refresh online.", "အွန်လိုင်းက အသစ်မရလို့ သိမ်းထားသောစာရင်းကို သုံးထားပါတယ်။"))
                        .ppText(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, PP.Space.s)
            }
            Group {
                if answer.metric == "over_budget" {
                    Text(answer.categories.isEmpty
                         ? store.text("No category budget is saved for this month.", "ဒီလအတွက် အမျိုးအစားဘတ်ဂျက် မသိမ်းထားပါ။")
                         : store.text("\(store.entryCount(overCount)) categories over budget", "ဘတ်ဂျက်ကျော်သော အမျိုးအစား \(store.entryCount(overCount)) ခု"))
                        .ppText(.sectionHeading)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    MoneyText(store.money(answer.total), variant: .large)
                        .accessibilityIdentifier("voice-answer-total")
                }
            }
            .padding(.top, PP.Space.m)
            if !answer.categories.isEmpty { PPDivider().padding(.top, PP.Space.m) }
            ForEach(Array(answer.categories.enumerated()), id: \.element.id) { index, category in
                EntryRow(category: category.category, title: store.categoryTitle(category.category),
                         subtitle: category.limit.map { store.text("of ", "ကန့်သတ်ငွေ ") + store.money($0) },
                         amount: store.money(category.amount), role: category.over ? .clay : .ink,
                         showsDivider: index < answer.categories.count - 1 || answer.metric == "list")
            }
            if answer.metric == "list" {
                if answer.entries.isEmpty {
                    Text(store.text("No expenses in this period.", "ဒီကာလမှာ အသုံးစရိတ် မရှိပါ။")).ppText(.secondary).padding(.top, PP.Space.m)
                }
                let shown = Array(answer.entries.prefix(100))
                ForEach(Array(shown.enumerated()), id: \.element.id) { index, entry in
                    EntryRow(category: entry.category, title: entry.description,
                             subtitle: EntryDates.medium(entry.date, locale: store.displayLocale) + " · " + store.categoryTitle(entry.category),
                             amount: store.money(entry.amountKyat), showsDivider: index < shown.count - 1)
                }
                if answer.entries.count > 100 {
                    Text(store.text("Showing the latest 100 entries. The total includes all matching entries.", "နောက်ဆုံးစာရင်း ၁၀၀ ခု ပြထားပါတယ်။ စုစုပေါင်းမှာ ကိုက်ညီသောစာရင်းအားလုံး ပါပါတယ်။"))
                        .ppText(.caption)
                        .padding(.top, PP.Space.s)
                }
            }
        }
    }
}

#Preview {
    VStack(spacing: 24) {
        VoiceWaveform(levels: VoiceWaveform.sample)
        VoiceWaveform(levels: nil, height: 48)
    }
    .padding(20)
    .background(PP.Color.paper)
}
