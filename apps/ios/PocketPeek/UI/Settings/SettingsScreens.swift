import SwiftUI
import UserNotifications
import PocketPeekCore

/// 21 Settings. Pushed from the gear button on Overview and Budgets (`router.push(.settings)`).
struct SettingsScreen: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.scenePhase) private var scenePhase

    @State private var addingAccount = false
    @State private var confirmSignOut = false
    @State private var aiReset = false
    @State private var notificationsDenied = false
    @State private var reminderBusy = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: PP.Space.cardGap) {
                if let user = store.session?.user {
                    SettingsIdentityCard(name: user.fullName, email: user.email)
                }
                preferences
                SettingsVoiceSection(voice: store.voice)
                data
                about
                account
                #if DEBUG
                // Keep this block: it is how the design-lab data fixture is switched on the device.
                if store.isDesignLab { DesignLabSwitcher() }
                #endif
            }
            .padding(.horizontal, PP.Space.screen)
            .padding(.top, PP.Space.m)
            .ppScrollBottomPadding()
        }
        .disabled(store.deleting)
        .ppPushedNavBar(store.text("Settings", "ဆက်တင်"))
        .confirmationDialog(store.text("Sign out? Your local entries will be kept on this iPhone.",
                                       "အကောင့်ထွက်မလား။ ဒီဖုန်းရှိစာရင်းတွေကို ထိန်းထားပါမည်။"),
                            isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button(store.text("Sign out", "အကောင့်ထွက်မည်"), role: .destructive) { Task { await store.signOut() } }
            Button(store.text("Cancel", "မလုပ်တော့ပါ"), role: .cancel) {}
        }
        .sheet(isPresented: $addingAccount) {
            AuthFlow(relogin: true)
                .environmentObject(store)
                .ppErrorBanner()
                .presentationBackground(PP.Color.paper)
        }
        .task { await checkNotifications() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await checkNotifications() } }
        }
        .onChange(of: store.session?.user.id) { _, _ in addingAccount = false }
        .onDisappear { aiReset = false }
    }

    // MARK: Preferences

    private var preferences: some View {
        VStack(alignment: .leading, spacing: PP.Space.s) {
            SettingsSection(store.text("Preferences", "စိတ်ကြိုက်ပြင်ဆင်မှု")) {
                languageRow
                SettingsToggleRow(title: store.text("Myanmar numerals", "မြန်မာဂဏန်း"), isOn: $store.myanmarDigits)
                SettingsToggleRow(title: store.text("Month-end balance reminder", "လကုန်လက်ကျန်ငွေ သတိပေးမည်"),
                                  isOn: Binding(get: { store.remindersEnabled }, set: reminderChanged))
                    .disabled(reminderBusy)
                    .accessibilityIdentifier("settings.reminder")
                SettingsRow(store.text("Remind me tonight", "ဒီည သတိပေးပါ"), tint: PP.Color.forest, medium: true,
                            showsDivider: false, action: remindTonight)
                    .disabled(reminderBusy)
            }
            if notificationsDenied {
                SettingsNotice(kind: .error,
                               message: store.text("Notifications are turned off for Pocket Peek. Allow them in iPhone Settings to get month-end reminders.",
                                                   "Pocket Peek အတွက် အသိပေးချက်တွေ ပိတ်ထားပါတယ်။ လကုန်သတိပေးချက် ရရန် iPhone ဆက်တင်မှာ ခွင့်ပြုပါ။"),
                               systemImage: "bell.slash",
                               actionTitle: store.text("Open iPhone Settings", "iPhone ဆက်တင် ဖွင့်မည်"),
                               action: openSystemSettings)
                    .accessibilityIdentifier("settings.reminder.denied")
            }
        }
    }

    private var languageRow: some View {
        Menu {
            Picker(store.text("Language", "ဘာသာစကား"), selection: $store.language) {
                Text("English").tag("en")
                Text("မြန်မာ").tag("my")
            }
        } label: {
            SettingsRow(store.text("Language", "ဘာသာစကား")) {
                HStack(spacing: 6) {
                    Text(store.language == "my" ? "မြန်မာ" : "English").ppText(.body, color: PP.Color.muted)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PP.Color.muted)
                        .accessibilityHidden(true)
                }
            }
        }
        .accessibilityIdentifier("settings.language")
    }

    // MARK: Data

    private var data: some View {
        let failed = store.failedCount
        return VStack(alignment: .leading, spacing: PP.Space.s) {
            SettingsSection(store.text("Data", "ဒေတာ")) {
                SettingsRow(store.text("Sync", "ချိတ်ဆက်မှု"), detail: syncTitle) {
                    if store.syncing {
                        ProgressView().tint(PP.Color.forest)
                    } else {
                        Image(systemName: syncSymbol).font(.system(size: 18, weight: .regular))
                            .foregroundStyle(store.requiresSignIn ? PP.Color.clay : PP.Color.sage)
                            .accessibilityHidden(true)
                    }
                }
                if failed > 0 {
                    SettingsRow(store.text("Needs attention", "စစ်ဆေးရန်လို"), tint: PP.Color.clay) {
                        Text(failed.formatted(.number.locale(store.displayLocale))).ppText(.bodyStrong, color: PP.Color.clay)
                    }
                }
                if store.requiresSignIn {
                    SettingsRow(store.text("Sign in to sync", "ချိတ်ဆက်ရန် ဝင်ပါ"), tint: PP.Color.forest, medium: true) {
                        router.present(.reauthenticate)
                    }
                } else {
                    SettingsRow(store.text("Sync now", "အခုချိတ်ဆက်မည်"), tint: PP.Color.forest, medium: true) {
                        Task { await store.sync() }
                    }
                    .disabled(store.syncing || store.isDemo)
                    .accessibilityIdentifier("settings.sync")
                }
                SettingsRow(store.text("Ask before using AI again", "AI သုံးမီ ထပ်မေးပါ"), showsDivider: false) {
                    guard let owner = store.session?.user.id else { return }
                    store.setConsent("scan", owner: owner, allowed: false)
                    store.setConsent("voice", owner: owner, allowed: false)
                    aiReset = true
                } trailing: { SettingsChevron() }
            }
            if store.budgetOffline {
                Text(store.text("Offline. Entries are saved on this iPhone and sync when you are back online.",
                                "အင်တာနက် မရှိပါ။ စာရင်းတွေကို ဒီဖုန်းမှာ သိမ်းထားပြီး အင်တာနက်ပြန်ရတဲ့အခါ ချိတ်ဆက်ပါမယ်။"))
                    .ppText(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, PP.Space.xs)
            }
            if aiReset {
                SettingsNotice(kind: .info,
                               message: store.text("Pocket Peek will ask again before processing a scan or recognized words.",
                                                   "ပြေစာနဲ့ မှတ်မိတဲ့စကားလုံးတွေကို AI နဲ့ မဖတ်ခင် ထပ်မေးပါမယ်။"),
                               systemImage: "checkmark.circle")
            }
        }
    }

    private var syncTitle: String {
        if store.isDemo { return store.text("Demo, no server connection", "ဒီမို၊ ဆာဗာနဲ့ မချိတ်ထားပါ") }
        if store.requiresSignIn { return store.text("Sign in to sync", "ချိတ်ဆက်ရန် အကောင့်ဝင်ပါ") }
        if store.syncing { return store.text("Syncing…", "ချိတ်ဆက်နေသည်…") }
        if store.pendingCount > 0 {
            return store.text("Waiting to sync", "ချိတ်ဆက်ရန်ကျန်") + " · " + store.pendingCount.formatted(.number.locale(store.displayLocale))
        }
        return store.text("All entries are saved", "စာရင်းအားလုံး သိမ်းထားပြီး")
    }

    private var syncSymbol: String {
        if store.requiresSignIn { return "exclamationmark.circle" }
        if store.isDemo { return "internaldrive" }
        return store.pendingCount > 0 ? "arrow.triangle.2.circlepath" : "checkmark.circle"
    }

    // MARK: About and account

    private var about: some View {
        SettingsSection(store.text("About", "အကြောင်း")) {
            if let url = URL(string: "https://budgetwis3.vercel.app/privacy") {
                Link(destination: url) {
                    SettingsRow(store.text("Privacy policy", "ကိုယ်ရေးအချက်အလက်မူဝါဒ")) { SettingsChevron() }
                }
                .buttonStyle(.plain)
            }
            SettingsRow(store.text("Version", "ဗားရှင်း"), showsDivider: false) {
                Text(version).ppText(.body, color: PP.Color.muted)
            }
        }
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? ""
        let build = info?["CFBundleVersion"] as? String ?? ""
        return build.isEmpty ? short : "\(short) (\(build))"
    }

    private var account: some View {
        let others = store.accounts.filter { $0.user.id != store.session?.user.id }
        return SettingsSection(store.text("Account", "အကောင့်")) {
            ForEach(others, id: \.user.id) { grant in
                SettingsRow(store.text("Switch to ", "ပြောင်းမည် ") + grant.user.email) {
                    Task {
                        do { try await store.activate(grant) } catch { store.error = error.localizedDescription }
                    }
                } trailing: { SettingsChevron() }
            }
            SettingsRow(store.text("Add another account", "နောက်ထပ်အကောင့်ထည့်မည်")) { addingAccount = true } trailing: { SettingsChevron() }
            SettingsRow(store.text("Sign out", "အကောင့်ထွက်မည်")) { confirmSignOut = true }
                .accessibilityIdentifier("settings.signout")
            SettingsRow(store.text("Delete account", "အကောင့်ဖျက်မည်"), tint: PP.Color.clay, showsDivider: false) {
                router.push(.deleteAccount)
            }
            .accessibilityIdentifier("settings.delete")
        }
    }

    // MARK: Reminders

    private func reminderChanged(_ enabled: Bool) {
        guard let owner = store.session?.user.id else { return }
        store.remindersEnabled = enabled
        reminderBusy = true
        Task {
            defer { reminderBusy = false }
            if enabled {
                do {
                    try await store.reminders.enable(ownerID: owner, months: store.monthPlans, language: store.language)
                } catch is CancellationError {
                } catch {
                    guard store.session?.user.id == owner else { return }
                    store.remindersEnabled = false
                    await store.reminders.cancel(ownerID: owner)
                    report(error)
                }
            } else {
                await store.reminders.cancel(ownerID: owner)
            }
            await checkNotifications()
        }
    }

    private func remindTonight() {
        guard let owner = store.session?.user.id else { return }
        reminderBusy = true
        Task {
            defer { reminderBusy = false }
            do {
                try await store.reminders.remindTonight(ownerID: owner, months: store.monthPlans, language: store.language)
                if store.session?.user.id == owner { store.remindersEnabled = true }
            } catch is CancellationError {
            } catch {
                if store.session?.user.id == owner { report(error) }
            }
            await checkNotifications()
        }
    }

    /// A refused permission is shown inline with a way to iPhone Settings; any other problem goes to the banner.
    private func report(_ error: Error) {
        if case ReminderService.ReminderError.denied = error {
            notificationsDenied = true
        } else {
            store.error = error.localizedDescription
        }
    }

    private func checkNotifications() async {
        #if DEBUG
        if SettingsDebug.state == "settings-denied" { notificationsDenied = true; return }
        #endif
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        notificationsDenied = status == .denied
    }

    private func openSystemSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }
}

/// The Voice section: the Burmese speech models (download, progress, cancel, remove) and the AI switch.
private struct SettingsVoiceSection: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject var voice: VoiceController
    @State private var confirmCellular = false
    @State private var confirmRemove = false

    private var busy: Bool { voice.state == .recording || voice.state == .transcribing }

    private var transfer: VoicePackTransferState {
        #if DEBUG
        switch SettingsDebug.state {
        case "settings-downloading": return .downloading(receivedBytes: VoiceModelStore.totalBytes / 3)
        case "settings-voice-failed": return .failed("The download could not be completed. Check your connection and try again.")
        default: break
        }
        #endif
        return voice.transfer
    }

    private var received: Int64? {
        switch transfer {
        case let .downloading(bytes), let .verifying(bytes): min(max(bytes, 0), VoiceModelStore.totalBytes)
        default: nil
        }
    }

    private var verifying: Bool { if case .verifying = transfer { true } else { false } }

    var body: some View {
        VStack(alignment: .leading, spacing: PP.Space.s) {
            SettingsSection(store.text("Voice", "အသံ"),
                            footer: store.text("Audio stays on your iPhone. Sending recognized words to AI requires your consent.",
                                               "အသံက ဒီဖုန်းမှာပဲ ရှိပါတယ်။ မှတ်မိသော စကားလုံးများကို AI ထံ ပို့ရန် သင့်ခွင့်ပြုချက် လိုပါတယ်။")) {
                SettingsRow(store.text("Burmese speech models", "မြန်မာအသံ မော်ဒယ်များ"), detail: status)
                if let received {
                    progress(received)
                    SettingsRow(store.text("Cancel download", "ဒေါင်းလုဒ် မလုပ်တော့ပါ"), tint: PP.Color.clay) { voice.cancelDownload() }
                } else if voice.modelsReady {
                    SettingsRow(store.text("Remove voice models", "အသံမော်ဒယ်များ ဖယ်မည်"), tint: PP.Color.clay) { confirmRemove = true }
                        .disabled(busy)
                } else {
                    SettingsRow(store.text("Download on Wi-Fi", "Wi-Fi ဖြင့် ဒေါင်းလုဒ်မည်"), tint: PP.Color.forest, medium: true) {
                        voice.downloadModels()
                    }
                    SettingsRow(store.text("Use mobile data…", "မိုဘိုင်းဒေတာ သုံးမည်…"), tint: PP.Color.forest, medium: true) {
                        confirmCellular = true
                    }
                }
                SettingsToggleRow(title: store.text("Interpret recognized words", "မှတ်မိသော စကားလုံးများကို အဓိပ္ပာယ်ဖော်မည်"),
                                  isOn: $store.cloudVoice, showsDivider: false)
            }
            if case let .failed(message) = transfer {
                SettingsNotice(kind: .error, message: message, systemImage: "exclamationmark.triangle")
            }
        }
        .confirmationDialog(store.text("Download \(voice.downloadSizeText) using mobile data?",
                                       "မိုဘိုင်းဒေတာနဲ့ \(voice.downloadSizeText) ဒေါင်းလုဒ်လုပ်မလား"),
                            isPresented: $confirmCellular, titleVisibility: .visible) {
            Button(store.text("Download with mobile data", "မိုဘိုင်းဒေတာဖြင့် ဒေါင်းလုဒ်မည်")) { voice.downloadModels(allowCellular: true) }
            Button(store.text("Cancel", "မလုပ်တော့ပါ"), role: .cancel) {}
        }
        .confirmationDialog(store.text("Remove the downloaded voice models?", "ဒေါင်းလုဒ်ထားသော အသံမော်ဒယ်တွေ ဖယ်မလား"),
                            isPresented: $confirmRemove, titleVisibility: .visible) {
            Button(store.text("Remove models", "မော်ဒယ်များ ဖယ်မည်"), role: .destructive) { Task { await voice.removeModels() } }
            Button(store.text("Cancel", "မလုပ်တော့ပါ"), role: .cancel) {}
        }
    }

    private var status: String {
        if received != nil { return store.text("Setting up", "ထည့်သွင်းနေသည်") }
        if busy { return store.text("In use", "သုံးနေသည်") }
        if voice.modelsReady { return voice.downloadSizeText + store.text(" on this iPhone", " ဒီဖုန်းထဲတွင်") }
        return store.text("Not installed", "မထည့်သွင်းရသေးပါ") + " · " + voice.downloadSizeText
    }

    private func progress(_ received: Int64) -> some View {
        let total = VoiceModelStore.totalBytes
        let megabytes = { (bytes: Int64) in (bytes / 1_000_000).formatted(.number.locale(store.displayLocale)) }
        let percent = (total > 0 ? Double(received) / Double(total) : 0).formatted(.percent.precision(.fractionLength(0)).locale(store.displayLocale))
        return VStack(alignment: .leading, spacing: 6) {
            Text(verifying ? store.text("Verifying model files", "မော်ဒယ်ဖိုင်များ စစ်ဆေးနေသည်")
                           : store.text("Downloading voice models", "အသံမော်ဒယ်များ ဒေါင်းလုဒ်လုပ်နေသည်"))
                .ppText(.secondaryMedium, color: PP.Color.ink)
                .fixedSize(horizontal: false, vertical: true)
            ProgressBar(spent: received, limit: total)
            Text("\(megabytes(received)) / \(megabytes(total)) MB · \(percent)").ppText(.secondary)
        }
        .padding(.vertical, PP.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { PPDivider() }
        .accessibilityElement(children: .combine)
    }
}
