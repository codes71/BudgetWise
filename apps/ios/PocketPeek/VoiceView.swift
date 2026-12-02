import AVFAudio
import SwiftUI
import UIKit
import PocketPeekCore

struct VoiceView: View {
    @EnvironmentObject private var store: AppStore
    var isModal = false
    var body: some View { VoiceContent(voice: store.voice, isModal: isModal) }
}

struct VoicePackProgress: View {
    @EnvironmentObject private var store: AppStore
    let receivedBytes: Int64
    let verifying: Bool

    var body: some View {
        let total = VoiceModelStore.totalBytes
        let fraction = Double(receivedBytes) / Double(total)
        let percent = fraction.formatted(.percent.precision(.fractionLength(0)).locale(store.displayLocale))
        let number = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1)).locale(store.displayLocale)
        let receivedMB = (Double(receivedBytes) / 1_000_000).formatted(number)
        let totalMB = (Double(total) / 1_000_000).formatted(number)
        let details = receivedMB + " / " + totalMB + " MB · " + percent
        let title = verifying ? store.text("Verifying model files", "မော်ဒယ်ဖိုင်များ စစ်ဆေးနေသည်")
                              : store.text("Downloading voice models", "အသံမော်ဒယ်များ ဒေါင်းလုဒ်လုပ်နေသည်")
        VStack(alignment: .leading, spacing: 6) {
            if verifying {
                HStack {
                    ProgressView()
                    Text(title)
                }
            } else {
                ProgressView(value: fraction) {
                    Text(title)
                }
            }
            Text(details).font(.footnote.monospacedDigit())
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(details)
    }
}

private struct VoiceDraft: Codable {
    var transcripts = [""]
    var result: VoiceResult?
}

private struct VoiceContent: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject var voice: VoiceController
    let isModal: Bool
    @State private var mode: InputMode = .record
    @State private var levels = Array(repeating: Float(0), count: 52)
    @State private var microphoneAccess = AVAudioApplication.shared.recordPermission
    @State private var askingPermission = false
    @State private var pendingRecording = false
    @State private var active = false
    @State private var recordingProblem: String?
    private enum InputMode { case record, type }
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
    @State private var loaded = false
    @State private var resultWords: [String]?

    private var busy: Bool { parsing || voice.state == .transcribing }
    private var words: [String] { draft.transcripts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } }
    private var hasDraft: Bool { !words.isEmpty || draft.result != nil }
    private var sameOwner: Bool { !owner.isEmpty && store.session?.user.id == owner }

    private var hasModels: Bool {
        #if DEBUG
        if usingDemoRecording { return true }
        #endif
        return voice.modelsReady
    }
    #if DEBUG
    private var usingDemoRecording: Bool {
        store.isDemo && ProcessInfo.processInfo.arguments.contains("-voice-parity-fixture") && owner == "local-demo"
    }
    #endif
    private var needsSetup: Bool { mode == .record && !hasModels }
    private var hasParsedEntries: Bool {
        draft.result?.intent == "add" && draft.result?.entries.isEmpty == false
    }

    var body: some View {
        Group {
            if !loaded {
                ProgressView()
            } else if needsSetup {
                voiceSetup
            } else if mode == .type, hasParsedEntries, let result = draft.result {
                DraftReviewView(entries: result.entries, source: .voice, owner: owner,
                                transcript: Finance.apiPrefix(result.heard.isEmpty ? words.joined(separator: "\n") : result.heard, maxUTF16: 2000),
                                onSaved: { dismiss() })
            } else {
                capture
            }
        }
        .onChange(of: voice.elapsed) { _, _ in
            guard voice.state == .recording else { return }
            levels = Array(levels.dropFirst()) + [min(1, max(0, voice.level))]
        }
        .onChange(of: voice.state) { _, state in
            if state != .recording { levels = Array(repeating: 0, count: 52) }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(needsSetup ? store.text("AI setup", "AI ပြင်ဆင်မှု") : store.text("Voice entry", "အသံဖြင့်စာရင်းထည့်မည်"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isModal {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: {
                        Label(store.text("Close", "ပိတ်မည်"), systemImage: "xmark")
                    }
                }
            }
            if loaded, !needsSetup {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button(store.text("Discard draft", "မူကြမ်းဖျက်မည်"), role: .destructive) { showDiscard = true }
                        if voice.modelsReady {
                            Button(store.text("Remove voice models", "အသံမော်ဒယ်များ ဖယ်မည်"), role: .destructive) { showRemove = true }
                                .disabled(busy || voice.state == .recording)
                        }
                    } label: {
                        Label(store.text("Voice options", "အသံဆိုင်ရာ ရွေးချယ်စရာများ"), systemImage: "ellipsis")
                    }
                }
            }
        }
        .onAppear {
            active = true
            if !loaded {
                load()
                pendingRecording = isModal && !hasDraft
            }
            startIfRequested()
        }
        .onChange(of: voice.modelsReady) { _, ready in
            if ready {
                if hasDraft, hasModels { mode = .type }
                startIfRequested()
            }
        }
        .onChange(of: draft.transcripts) { _, value in
            if resultWords != value { draft.result = nil; answer = nil; resultWords = nil }
            persist()
        }
        .onChange(of: store.transactions) { _, _ in
            if let question = draft.result?.question { answer = makeAnswer(question, stale: (answer?.stale ?? true) || store.pendingCount > 0) }
        }
        .onChange(of: store.session?.user.id) { _, _ in work?.cancel(); voice.cancel(); dismiss() }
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
            Button(store.text("Discard draft", "မူကြမ်းဖျက်မည်"), role: .destructive) {
                guard sameOwner else { return }
                work?.cancel()
                voice.cancel()
                draft = VoiceDraft()
                resultWords = nil
                answer = nil
                error = nil
                recordingProblem = nil
                store.clearDraft(owner: owner, key: "voice")
                store.clearDraft(owner: owner, key: "voice-review")
            }
        }
    }

    private var capture: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(screenTitle).font(store.journalFont(.largeTitle, weight: .bold)).accessibilityAddTraits(.isHeader)
                if mode == .record {
                    recorder
                } else {
                    VoiceWaveformCard(levels: nil, height: 76)
                    wordsSection
                    if draft.result != nil { results }
                    interpretation
                    if let error { NoticeView(message: error) }
                }
            }.frame(maxWidth: 580, alignment: .leading).padding(20).frame(maxWidth: .infinity)
        }
        .background(PeekTheme.ground)
        .safeAreaInset(edge: .bottom) {
            CaptureActionBar {
                if mode == .record {
                    recordActions
                    Button(store.text("Type instead", "စာသားရိုက်ထည့်မည်")) {
                        pendingRecording = false
                        work?.cancel(); voice.cancel(); makeLocalEntry()
                    }.buttonStyle(CaptureSecondaryStyle()).disabled(voice.state == .transcribing)
                } else { textActions }
            }
        }
    }

    private var screenTitle: String {
        if mode == .type {
            if parsing { return store.text("Reading words", "စာသားဖတ်နေသည်") }
            if answer != nil { return store.text("Your spending", "သင့်အသုံးစရိတ်") }
            if draft.result?.intent == "add" { return store.text("Review entries", "စာရင်းစစ်ဆေးမည်") }
            if draft.result?.intent == "other" { return store.text("Try different words", "စာသားပြောင်းကြည့်ပါ") }
            return draft.transcripts.count > 1 ? store.text("Check your words", "သင့်စာသားစစ်ပါ") : store.text("Your words", "သင့်စာသား")
        }
        return recordingTitle
    }

    private var voiceSetup: some View {
        AISetupView(icon: "PocketMicrophone",
                    title: store.text("Set up Burmese voice", "မြန်မာအသံ ပြင်ဆင်မည်"),
                    summary: store.text("Download the speech models once to record Burmese entries. Audio stays on this iPhone.", "မြန်မာလို အသံသွင်းဖို့ အသံမော်ဒယ်တွေကို တစ်ကြိမ် ဒေါင်းလုဒ်လုပ်ပါ။ အသံက ဒီ iPhone မှာပဲ ရှိပါမယ်။")) {
            if let bytes = voice.transferredBytes {
                VoicePackProgress(receivedBytes: bytes, verifying: voice.verifyingModels)
                Text(store.text("The download continues when you leave this screen.", "ဒီမျက်နှာပြင်မှ ထွက်လျှင်လည်း ဒေါင်းလုဒ် ဆက်လုပ်နေပါမယ်။"))
                    .font(.subheadline).foregroundStyle(PeekTheme.muted)
            } else {
                CaptureAmountRow(title: store.text("On-device models", "ဖုန်းထဲရှိ မော်ဒယ်များ"),
                                 detail: store.text("Burmese speech recognition", "မြန်မာအသံ ဖတ်ရှုခြင်း"),
                                 amount: store.text("1.1 GB", "၁.၁ GB"))
            }
            if case .failed(let message) = voice.transfer { NoticeView(message: message) }
        } actions: {
            if voice.transferredBytes != nil {
                Button(store.text("Cancel download", "ဒေါင်းလုဒ် ရပ်မည်")) { voice.cancelDownload() }.buttonStyle(CaptureSecondaryStyle())
            } else {
                Button(store.text("Download on Wi-Fi", "Wi-Fi ဖြင့် ဒေါင်းလုဒ်မည်")) { voice.downloadModels() }
                    .buttonStyle(PeekButtonStyle()).disabled(!sameOwner)
                Button(store.text("Use mobile data…", "မိုဘိုင်းဒေတာ သုံးမည်…")) { showCellular = true }
                    .buttonStyle(CaptureSecondaryStyle()).disabled(!sameOwner)
            }
            Button(hasDraft ? store.text("Continue draft", "မူကြမ်းဆက်ရေးမည်") : store.text("Type instead", "စာသားရိုက်ထည့်မည်")) {
                pendingRecording = false
                if hasDraft { mode = .type } else { makeLocalEntry() }
            }.frame(minHeight: 44)
        }
    }

    @ViewBuilder private var recorder: some View {
        VoiceWaveformCard(levels: voice.state == .recording ? levels : nil)
        if voice.state == .transcribing {
            ProgressView(store.text("Recognizing speech…", "အသံစာသား ဖတ်နေသည်…"))
        } else if voice.state == .recording {
            VStack(spacing: 8) {
                Image(systemName: "stop.fill").font(.title2).foregroundStyle(PeekTheme.coralText)
                    .frame(width: 68, height: 68).background(PeekTheme.coral.opacity(0.16), in: Circle())
                    .accessibilityHidden(true)
                let seconds = Int64(min(voice.elapsed, Double(voice.maximumRecordingSeconds)))
                Text(Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond).locale(store.displayLocale)) + " / " +
                     Duration.seconds(voice.maximumRecordingSeconds).formatted(.time(pattern: .minuteSecond).locale(store.displayLocale)))
                    .font(.title.bold()).monospacedDigit()
            }.frame(maxWidth: .infinity)
        }
        Text(microphoneAccess == .denied
             ? store.text("Allow microphone access in Settings to record, or switch to Text.", "အသံသွင်းရန် ဆက်တင်တွင် မိုက်ခရိုဖုန်းကို ခွင့်ပြုပါ။ စာသားကိုလည်း ရွေးနိုင်ပါတယ်။")
             : store.text("Record up to 20 seconds. Both speech models run on your iPhone. You can edit the recognized words.", "စက္ကန့် ၂၀ အထိ အသံသွင်းနိုင်ပါတယ်။ အသံမော်ဒယ်နှစ်ခုလုံးက ဒီ iPhone မှာ အလုပ်လုပ်ပါတယ်။ အသံမှရသော စာသားကို ပြင်ဆင်နိုင်ပါတယ်။"))
            .font(.subheadline).foregroundStyle(PeekTheme.muted)
        if let recordingProblem { NoticeView(message: recordingProblem) }
        else if case .failed(let message) = voice.state { NoticeView(message: message) }
    }

    @ViewBuilder private var recordActions: some View {
        if voice.state == .transcribing {
            Button(store.text("Cancel recognition", "အသံဖတ်ခြင်း ရပ်မည်")) { work?.cancel(); voice.cancel() }
                .buttonStyle(CaptureSecondaryStyle())
        } else if microphoneAccess == .denied {
            if let url = URL(string: UIApplication.openSettingsURLString) {
                Link(store.text("Open iPhone Settings", "iPhone ဆက်တင် ဖွင့်မည်"), destination: url).buttonStyle(PeekButtonStyle())
            }
        } else {
            Button(voice.state == .recording ? finishLabel : store.text("Start recording", "အသံစသွင်းမည်"), action: recordAction)
                .buttonStyle(PeekButtonStyle()).disabled(!sameOwner || busy || askingPermission)
                .accessibilityIdentifier(voice.state == .recording ? "voice-stop" : "voice-start")
        }
    }

    @ViewBuilder private var textActions: some View {
        if parsing {
            Button(store.text("Cancel interpretation", "စာသားဖတ်ခြင်းကို ရပ်မည်")) { work?.cancel(); parsing = false }
                .buttonStyle(CaptureSecondaryStyle())
        } else if draft.result == nil, store.cloudVoice, !consented {
            Button(store.text("Allow and interpret words", "ခွင့်ပြုပြီး စာသားဖတ်မည်")) {
                guard sameOwner else { return }
                store.setConsent("voice", owner: owner, allowed: true)
                consented = true
                parse()
            }.buttonStyle(PeekButtonStyle()).disabled(!sameOwner || words.isEmpty || words.contains { $0.utf16.count > 500 })
        } else if draft.result == nil, store.cloudVoice {
            Button(store.text("Send words to AI", "စာသားကို AI ထံပို့မည်"), action: parse)
                .buttonStyle(PeekButtonStyle())
                .disabled(!sameOwner || busy || words.isEmpty || words.contains { $0.utf16.count > 500 })
                .accessibilityIdentifier("voice-parse")
        }
        if !parsing && draft.result == nil || draft.result?.intent == "other" {
            Button(store.text("Enter details myself", "အသေးစိတ် ကိုယ်တိုင်ထည့်မည်"), action: makeLocalEntry)
                .buttonStyle(CaptureSecondaryStyle())
        }
    }

    private var finishLabel: String {
        consented && store.cloudVoice ? store.text("Finish and send words to AI", "ရပ်ပြီး စာသားကို AI ထံပို့မည်") : store.text("Finish recording", "အသံသွင်းခြင်း ရပ်မည်")
    }

    private var recordingTitle: String {
        if voice.state == .transcribing { return store.text("Recognizing speech…", "အသံစာသား ဖတ်နေသည်…") }
        if voice.state == .recording { return store.text("Recording", "အသံသွင်းနေသည်") }
        if microphoneAccess == .denied { return store.text("Microphone access is off", "မိုက်ခရိုဖုန်း ခွင့်ပြုချက် ပိတ်ထားသည်") }
        return store.text("Record an entry", "အသံသွင်းပြီး စာရင်းထည့်ပါ")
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
                    acceptRecording(transcripts)
                } catch is CancellationError { }
                catch { if sameOwner && !Task.isCancelled { recordingProblem = error.localizedDescription } }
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

    private func acceptRecording(_ transcripts: [String], result: VoiceResult? = nil) {
        guard sameOwner else { return }
        draft = VoiceDraft(transcripts: transcripts, result: result)
        resultWords = result == nil ? nil : transcripts
        mode = .type
        recordingProblem = nil
        persist()
        guard result == nil, !words.isEmpty else { return }
        if !store.cloudVoice { makeLocalEntry() }
        else if consented, !store.isDemo { parse() }
    }

    private func makeLocalEntry() {
        guard sameOwner else { return }
        let heard = words.first ?? ""
        let entry = DraftEntry(type: .expense, amount: 0, category: "Other",
                               description: Finance.apiPrefix(heard, maxUTF16: 120), date: Finance.date())
        draft.result = VoiceResult(intent: "add", heard: heard, entries: [entry])
        resultWords = draft.transcripts
        mode = .type
        persist()
    }

    @ViewBuilder private var interpretation: some View {
        if !store.cloudVoice {
            NoticeView(message: store.text("Cloud voice parsing is off. Enable it in Settings to interpret words, or add an entry manually.",
                                           "Cloud ဖြင့် စာသားဖတ်ခြင်း ပိတ်ထားပါတယ်။ ဆက်တင်မှာ ဖွင့်ပါ သို့မဟုတ် စာရင်းကို ကိုယ်တိုင်ထည့်ပါ။"))
        } else if !consented {
            consentSection
        } else if parsing {
            ProgressView(store.text("Reading words…", "စာသားဖတ်နေသည်…"))
            Text(store.text("This may take about a minute.", "တစ်မိနစ်ခန့် ကြာနိုင်ပါတယ်။")).foregroundStyle(PeekTheme.muted)
        } else {
            DisclosureGroup(store.text("Data sharing", "အချက်အလက် မျှဝေခြင်း")) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(store.text("Words and category names go to Pocket Peek and Anthropic or OpenAI. Audio stays here.",
                                    "စကားလုံးနဲ့ အမျိုးအစားအမည်တွေကို Pocket Peek နဲ့ Anthropic သို့မဟုတ် OpenAI ထံပို့ပါတယ်။ အသံက ဒီမှာပဲ ရှိပါတယ်။"))
                        .font(.subheadline).foregroundStyle(PeekTheme.muted)
                    Button(store.text("Withdraw consent", "ခွင့်ပြုချက် ပြန်ရုပ်မည်"), role: .destructive) {
                        guard sameOwner else { return }
                        work?.cancel(); parsing = false
                        store.setConsent("voice", owner: owner, allowed: false)
                        consented = false
                    }
                }.padding(.vertical, 8)
            }
        }
    }

    @ViewBuilder private var results: some View {
        if draft.result?.intent == "other" {
            NoticeView(message: store.text("No entry or spending question was found. Change the words or add an entry manually.", "စာရင်း သို့မဟုတ် အသုံးစရိတ်မေးခွန်း မတွေ့ပါ။ စာသားပြောင်းပါ သို့မဟုတ် ကိုယ်တိုင်ထည့်ပါ။"))
        }
        if let answer { answerSection(answer) }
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

    private var wordsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(store.text("Your words", "သင့်စာသား")).font(.headline)
            ForEach(draft.transcripts.indices, id: \.self) { index in
                VStack(alignment: .leading, spacing: 8) {
                    if draft.transcripts.count > 1 {
                        Text(store.text(index == 0 ? "First reading" : "Second reading", index == 0 ? "ပထမ ဖတ်ဆိုချက်" : "ဒုတိယ ဖတ်ဆိုချက်")).font(.subheadline.weight(.semibold))
                    }
                    TextField(store.text("Type or edit your words", "စာသား ရိုက်ထည့်ပါ သို့မဟုတ် ပြင်ဆင်ပါ"),
                              text: $draft.transcripts[index], axis: .vertical)
                        .lineLimit(2...8)
                        .font(store.journalFont(.body))
                        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                        .background(PeekTheme.surface, in: RoundedRectangle(cornerRadius: 14))
                        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(PeekTheme.line) }
                        .accessibilityLabel(store.text("Words to interpret", "အဓိပ္ပာယ်ဖတ်မည့် စာသား"))
                        .accessibilityIdentifier("voice-heard")
                        .disabled(parsing || voice.state == .recording || voice.state == .transcribing)
                    if draft.transcripts[index].utf16.count > 500 {
                        Text(store.text("Shorten this reading before sending it.", "မပို့မီ ဒီစာသားကို အနည်းငယ်တိုပေးပါ။")).font(.caption).foregroundStyle(.red)
                    }
                }.padding(.vertical, 4)
            }
            Text(store.text("For example, “ဒီနေ့ ကော်ဖီ သုံးထောင်”.", "ဥပမာ၊ “ဒီနေ့ ကော်ဖီ သုံးထောင်”။"))
        }
    }

    private var consentSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(store.text("Before sending words", "စာသားမပို့ခင်"), systemImage: "lock.shield").font(.headline)
            Text(store.text("When available, recognized words, spending details and category names go to Pocket Peek and OpenAI or Anthropic to make draft entries or understand a spending question. Audio stays on your phone. After you finish a recording, its words will be sent automatically. Providers may retain inputs and outputs for safety or legal reasons, normally up to 30 days with exceptions.",
                            "အသံမှရသော စာသား၊ အသုံးစရိတ်အသေးစိတ်နဲ့ အမျိုးအစားအမည်တွေကို Pocket Peek နဲ့ OpenAI သို့မဟုတ် Anthropic ထံပို့ပြီး မူကြမ်းစာရင်းနဲ့ မေးခွန်းအဓိပ္ပာယ်ကို ဖတ်ပါတယ်။ အသံက သင့်ဖုန်းမှာပဲ ရှိပါတယ်။ အသံသွင်းပြီးလျှင် စာသားကို အလိုအလျောက် ပို့ပါမယ်။ လုံခြုံရေး သို့မဟုတ် ဥပဒေအကြောင်းကြောင့် ပံ့ပိုးသူတွေက စာသားတွေကို ပုံမှန်အားဖြင့် ရက် ၃၀ အထိ ထိန်းသိမ်းနိုင်ပြီး ခြွင်းချက်များ ရှိနိုင်ပါတယ်။"))
                .font(.subheadline)
        }
        .padding(16).background(PeekTheme.wash, in: RoundedRectangle(cornerRadius: 16))
    }

    private func answerSection(_ answer: LocalVoiceAnswer) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(store.text("From your saved spending", "သိမ်းထားသော အသုံးစရိတ်မှ")).font(.headline)
            Text("\(answer.from) → \(answer.to)").font(.caption).foregroundStyle(.secondary)
            if answer.stale { Label(store.text("Using the saved ledger. Could not refresh online.", "အွန်လိုင်းက အသစ်မရလို့ သိမ်းထားသောစာရင်းကို သုံးထားပါတယ်။"), systemImage: "wifi.slash").font(.footnote).foregroundStyle(.secondary) }
            if answer.metric == "over_budget" {
                if answer.categories.isEmpty { Text(store.text("No category budget is saved for this month.", "ဒီလအတွက် အမျိုးအစားဘတ်ဂျက် မသိမ်းထားပါ။")) }
                else { Text(store.text("\(answer.categories.filter { $0.over }.count) categories over budget", "ဘတ်ဂျက်ကျော်သော အမျိုးအစား \(answer.categories.filter { $0.over }.count) ခု")).font(.headline) }
            } else {
                Text(store.money(answer.total)).font(store.journalFont(.largeTitle, weight: .bold)).monospacedDigit()
                    .padding(18).foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
                    .background(PeekTheme.forest, in: RoundedRectangle(cornerRadius: 18)).accessibilityIdentifier("voice-answer-total")
            }
            ForEach(answer.categories) { category in
                CaptureAmountRow(title: store.categoryTitle(category.category),
                                 detail: category.limit.map { store.text("of ", "ကန့်သတ်ငွေ ") + store.money($0) } ?? "",
                                 amount: store.money(category.amount))
                    .foregroundStyle(category.over ? PeekTheme.coralText : PeekTheme.ink)
                Divider()
            }
            if answer.metric == "list" {
                if answer.entries.isEmpty { Text(store.text("No expenses in this period.", "ဒီကာလမှာ အသုံးစရိတ် မရှိပါ။")) }
                ForEach(answer.entries.prefix(100)) { entry in
                    HStack { VStack(alignment: .leading) { Text(entry.description); Text("\(entry.date) · \(entry.category)").font(.caption).foregroundStyle(.secondary) }; Spacer(); Text(store.money(entry.amountKyat)) }
                }
                if answer.entries.count > 100 { Text(store.text("Showing the latest 100 entries. The total includes all matching entries.", "နောက်ဆုံးစာရင်း ၁၀၀ ခု ပြထားပါတယ်။ စုစုပေါင်းမှာ ကိုက်ညီသောစာရင်းအားလုံး ပါပါတယ်။")).font(.footnote).foregroundStyle(.secondary) }
            }
        }
    }

    private func load() {
        guard !loaded, let id = store.session?.user.id else { return }
        owner = id; loaded = true
        draft = store.loadDraft(VoiceDraft.self, owner: id, key: "voice") ?? VoiceDraft()
        if draft.transcripts.isEmpty { draft.transcripts = [""] }
        if hasDraft, hasModels { mode = .type }
        resultWords = draft.result == nil ? nil : draft.transcripts
        consented = store.consent("voice", owner: id)
        if let question = draft.result?.question { answer = makeAnswer(question, stale: true) }
    }
    private func persist() {
        guard loaded, sameOwner else { return }
        if words.isEmpty && draft.result == nil {
            store.clearDraft(owner: owner, key: "voice")
        } else {
            store.saveDraft(draft, owner: owner, key: "voice")
        }
    }
    private func parse() {
        guard !store.isDemo else { error = store.text("Sign in to interpret words with AI. Demo mode makes no server calls.", "AI နဲ့ စကားလုံးဖတ်ရန် သင့်အကောင့်နဲ့ ဝင်ပါ။ ဒီမိုက ဆာဗာကို မခေါ်ပါ။"); return }
        guard sameOwner, !busy, store.cloudVoice, consented, let grant = store.session else { return }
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
                    answer = makeAnswer(question, stale: stale)
                }
            } catch is CancellationError { }
            catch { if !Task.isCancelled, sameOwner, owner == requestOwner { self.error = error.localizedDescription } }
        }
    }
    private func makeAnswer(_ question: VoiceQuestion, stale: Bool) -> LocalVoiceAnswer? {
        guard sameOwner, Finance.validDate(question.from), Finance.validDate(question.to), question.from <= question.to,
              ["total", "list", "over_budget"].contains(question.metric),
              question.category.map({ store.categories.contains($0) }) ?? true else { return nil }
        let from = question.metric == "over_budget" ? String(question.to.prefix(7)) + "-01" : question.from
        let entries = store.transactions.filter { $0.type == .expense && $0.date >= from && $0.date <= question.to && (question.category == nil || $0.category == question.category) }
        var grouped: [String: Int64] = [:]
        for entry in entries { grouped[entry.category] = boundedSum(grouped[entry.category] ?? 0, entry.amountKyat) }
        let totals: [VoiceCategoryTotal]
        if question.metric == "over_budget" {
            let askedMonth = String(question.to.prefix(7))
            let plan = store.monthPlans.first { $0.month == askedMonth }
            let limits = plan?.shares ?? (askedMonth == Finance.month() ? store.snapshot?.budgets ?? [] : [])
            totals = limits.filter { question.category == nil || $0.category == question.category }
                .map { VoiceCategoryTotal(category: $0.category, amount: grouped[$0.category] ?? 0, limit: Finance.roundedKyat($0.limit)) }
                .sorted { $0.over == $1.over ? $0.amount > $1.amount : $0.over }
        } else {
            totals = grouped.map { VoiceCategoryTotal(category: $0.key, amount: $0.value, limit: nil) }.sorted { $0.amount > $1.amount }
        }
        return LocalVoiceAnswer(metric: question.metric, from: from, to: question.to,
                                total: entries.reduce(0) { boundedSum($0, $1.amountKyat) }, categories: totals, entries: entries, stale: stale)
    }
    private func boundedSum(_ left: Int64, _ right: Int64) -> Int64 {
        let sum = left.addingReportingOverflow(right)
        return sum.overflow ? Finance.maxKyat : min(sum.partialValue, Finance.maxKyat)
    }
}

private struct VoiceCategoryTotal: Identifiable {
    var category: String
    var amount: Int64
    var limit: Int64?
    var id: String { category }
    var over: Bool { limit.map { amount > $0 } ?? false }
}
private struct LocalVoiceAnswer {
    var metric: String
    var from: String
    var to: String
    var total: Int64
    var categories: [VoiceCategoryTotal]
    var entries: [TransactionDTO]
    var stale: Bool
}


struct VoiceWaveformCard: View {
    let levels: [Float]?
    var height: CGFloat = 146
    var body: some View {
        Canvas { context, size in
            let count = levels?.count ?? 42
            guard count > 0 else { return }
            let pitch = size.width / CGFloat(count)
            for index in 0..<count {
                let level = levels.map { CGFloat($0[index]) } ??
                    (0.11 + 0.42 * abs(sin(CGFloat(index) * 0.43) * cos(CGFloat(index) * 0.22)))
                let height = max(3, min(1, level) * size.height)
                let rect = CGRect(x: CGFloat(index) * pitch, y: (size.height - height) / 2,
                                  width: max(2, pitch * 0.54), height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(Color(hex: 0x82BCA3)))
            }
        }.padding(.horizontal, 28).padding(.vertical, 22).frame(height: height)
            .background(PeekTheme.forest, in: RoundedRectangle(cornerRadius: 20)).accessibilityHidden(true)
    }
}
