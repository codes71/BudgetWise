import SwiftUI
import PocketPeekCore

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore
    @State private var accountSheet: AccountTask?
    @State private var signOut = false
    @State private var consentCleared = false

    private enum AccountTask: String, Identifiable {
        case signIn, reauthenticate, deletion
        var id: String { rawValue }
    }

    var body: some View {
        List {
            identity
                .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 12, trailing: 20))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            display
            VoiceModelSettings(voice: store.voice)
            sync
            reminders
            account
            privacy
            about
        }
        .listStyle(.grouped)
        .listSectionSpacing(12)
        .environment(\.defaultMinListRowHeight, 52)
        .frame(maxWidth: 640).frame(maxWidth: .infinity)
        .scrollContentBackground(.hidden)
        .background(PeekTheme.ground)
        .tint(PeekTheme.accent)
        .navigationTitle(store.text("Settings", "ဆက်တင်"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .disabled(store.deleting)
        .sheet(item: $accountSheet) { task in
            NavigationStack {
                switch task {
                case .signIn: AuthView(relogin: true)
                case .reauthenticate: AuthView(relogin: true, reauthenticating: true)
                case .deletion: DeleteAccountView()
                }
            }
            .presentationDragIndicator(.visible)
        }
    }

    @ViewBuilder private var identity: some View {
        if let user = store.session?.user {
            HStack(spacing: 14) {
                BrandMark(size: 38)

                VStack(alignment: .leading, spacing: 4) {
                    if let name = user.fullName, !name.isEmpty {
                        Text(name).font(.headline)
                        Text(user.email).font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        Text(user.email).font(.headline)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(PeekTheme.wash, in: RoundedRectangle(cornerRadius: 16))
            .accessibilityElement(children: .combine)
        }
    }

    private var account: some View {
        PreferenceSection(title: store.text("Account", "အကောင့်")) {
            ForEach(store.accounts.filter { $0.user.id != store.session?.user.id }, id: \.user.id) { grant in
                Button(store.text("Switch to ", "ပြောင်းမည် ") + grant.user.email) {
                    Task {
                        do { try await store.activate(grant) }
                        catch { store.error = error.localizedDescription }
                    }
                }
            }
            Button { accountSheet = .signIn } label: {
                Label(store.text("Add another account", "နောက်ထပ်အကောင့်ထည့်မည်"), systemImage: "person.badge.plus")
            }
            Button(store.text("Sign out", "အကောင့်ထွက်မည်"), role: .destructive) { signOut = true }
                .confirmationDialog(store.text("Sign out? Your local entries will be kept on this iPhone.", "အကောင့်ထွက်မလား။ ဒီဖုန်းရှိစာရင်းတွေကို ထိန်းထားပါမည်။"), isPresented: $signOut, titleVisibility: .visible) {
                    Button(store.text("Sign out", "အကောင့်ထွက်မည်"), role: .destructive) { Task { await store.signOut() } }
                }
        }
    }

    private var display: some View {
        PreferenceSection(title: store.text("Display", "အပြင်အဆင်")) {
            Picker(selection: $store.language) {
                Text("English").tag("en")
                Text("မြန်မာ").tag("my")
            } label: { Label(store.text("Language", "ဘာသာစကား"), systemImage: "globe") }
            .pickerStyle(.menu)
            Toggle(isOn: $store.myanmarDigits) {
                Label(store.text("Myanmar numerals", "မြန်မာဂဏန်း"), systemImage: "number")
            }
        }
    }

    private var sync: some View {
        PreferenceSection(title: store.text("Sync", "ချိတ်ဆက်မှု")) {
            Label {
                VStack(alignment: .leading, spacing: 3) {
                    Text(syncTitle)
                    if store.isDemo {
                        Text(store.text("Demo, no server connection", "ဒီမို၊ ဆာဗာနဲ့ မချိတ်ထားပါ"))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            } icon: {
                if store.syncing { ProgressView() }
                else { Image(systemName: store.requiresSignIn || store.failedCount > 0 ? "exclamationmark.icloud" : store.pendingCount > 0 ? "icloud.and.arrow.up" : "checkmark.circle") }
            }
            if store.failedCount > 0 {
                LabeledContent(store.text("Needs attention", "စစ်ဆေးရန်လို"), value: String(store.failedCount))
                    .foregroundStyle(PeekTheme.coralText)
            }
            if store.requiresSignIn { Button(store.text("Sign in to sync", "ချိတ်ဆက်ရန် ဝင်ပါ")) { accountSheet = .reauthenticate } }
            else { Button(store.text("Sync now", "အခုချိတ်ဆက်မည်")) { Task { await store.sync() } }.disabled(store.syncing || store.isDemo) }
        }
    }

    private var syncTitle: String {
        if store.isDemo { return store.text("Demo data", "ဒီမို နမူနာစာရင်း") }
        if store.requiresSignIn { return store.text("Sign in to sync", "ချိတ်ဆက်ရန် အကောင့်ဝင်ပါ") }
        if store.syncing { return store.text("Syncing…", "ချိတ်ဆက်နေသည်…") }
        if store.pendingCount > 0 { return store.text("Waiting to sync", "ချိတ်ဆက်ရန်ကျန်") + " · " + String(store.pendingCount) }
        return store.text("All entries are saved", "စာရင်းအားလုံး သိမ်းထားပြီး")
    }

    private var reminders: some View {
        PreferenceSection(title: store.text("Reminders", "သတိပေးချက်")) {
            Toggle(isOn: Binding(
                get: { store.remindersEnabled },
                set: { reminderChanged($0) }
            )) { Label(store.text("Month-end balance reminder", "လကုန်လက်ကျန်ငွေ သတိပေးမည်"), systemImage: "bell") }
            Button(store.text("Remind me tonight", "ဒီည သတိပေးပါ")) {
                guard let owner = store.session?.user.id else { return }
                Task {
                    do {
                        try await store.reminders.remindTonight(ownerID: owner, months: store.monthPlans, language: store.language)
                        if store.session?.user.id == owner { store.remindersEnabled = true }
                    } catch {
                        if store.session?.user.id == owner { store.error = error.localizedDescription }
                    }
                }
            }
        }
    }

    private func reminderChanged(_ enabled: Bool) {
        guard let owner = store.session?.user.id else { return }
        store.remindersEnabled = enabled
        Task {
            if enabled {
                do { try await store.reminders.enable(ownerID: owner, months: store.monthPlans, language: store.language) }
                catch is CancellationError { return }
                catch {
                    guard store.session?.user.id == owner else { return }
                    store.remindersEnabled = false
                    await store.reminders.cancel(ownerID: owner)
                    if store.session?.user.id == owner { store.error = error.localizedDescription }
                }
            } else { await store.reminders.cancel(ownerID: owner) }
        }
    }

    private var privacy: some View {
        PreferenceSection(title: store.text("Privacy", "ကိုယ်ရေးအချက်အလက်")) {
            Link(store.text("Privacy policy", "ကိုယ်ရေးအချက်အလက်မူဝါဒ"), destination: URL(string: "https://budgetwis3.vercel.app/privacy")!)
            Button(store.text("Ask before using AI again", "AI သုံးမီ ထပ်မေးပါ")) {
                guard let owner = store.session?.user.id else { return }
                store.setConsent("scan", owner: owner, allowed: false)
                store.setConsent("voice", owner: owner, allowed: false)
                consentCleared = true
            }
            Button(store.text("Delete account", "အကောင့်ဖျက်မည်"), role: .destructive) { accountSheet = .deletion }
            if consentCleared {
                Text(store.text("Pocket Peek will ask again before processing a scan or recognized words.", "ပြေစာနဲ့ မှတ်မိတဲ့စကားလုံးတွေကို AI နဲ့ မဖတ်ခင် ထပ်မေးပါမယ်။"))
            }
        }
        .onDisappear { consentCleared = false }
    }

    private var about: some View {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? ""
        let build = info?["CFBundleVersion"] as? String ?? ""
        return PreferenceSection(title: store.text("About", "အကြောင်း")) {
            LabeledContent(store.text("Version", "ဗားရှင်း"), value: version + " (" + build + ")")
        }
    }
}

private struct PreferenceSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        Section {
            content
        } header: {
            PreferenceHeading(title: title)
        }
        .listRowBackground(Color.clear)
        .listRowSeparatorTint(PeekTheme.line)
        .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 6, trailing: 20))
    }
}

private struct PreferenceHeading: View {
    @EnvironmentObject private var store: AppStore
    let title: String

    var body: some View {
        Text(title)
            .font(store.journalFont(.headline, weight: .bold))
            .foregroundStyle(PeekTheme.ink)
            .textCase(nil)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct VoiceModelSettings: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject var voice: VoiceController
    @State private var confirmCellular = false
    @State private var confirmRemove = false

    var body: some View {
        Section {
            Label {
                VStack(alignment: .leading, spacing: 3) {
                    Text(store.text("Burmese speech models", "မြန်မာအသံ မော်ဒယ်များ"))
                    Text(status).font(.footnote).foregroundStyle(.secondary)
                }
            } icon: { Image(systemName: "waveform") }
            if voice.transferredBytes != nil {
                Button(store.text("Cancel download", "ဒေါင်းလုဒ် မလုပ်တော့ပါ")) { voice.cancelDownload() }
            } else if voice.modelsReady {
                Button(store.text("Remove voice models", "အသံမော်ဒယ်များ ဖယ်မည်"), role: .destructive) { confirmRemove = true }
                    .disabled(voice.state == .recording || voice.state == .transcribing)
                    .confirmationDialog(store.text("Remove the downloaded voice models?", "ဒေါင်းလုဒ်ထားသော အသံမော်ဒယ်တွေ ဖယ်မလား"), isPresented: $confirmRemove, titleVisibility: .visible) {
                        Button(store.text("Remove models", "မော်ဒယ်များ ဖယ်မည်"), role: .destructive) {
                            Task {
                                guard voice.state != .recording, voice.state != .transcribing else { return }
                                await voice.removeModels()
                            }
                        }
                    }
            } else {
                Button(store.text("Download on Wi-Fi", "Wi-Fi ဖြင့် ဒေါင်းလုဒ်မည်")) { voice.downloadModels() }
                    .accessibilityIdentifier("settings-model-download")
            }
            if let bytes = voice.transferredBytes {
                VoicePackProgress(receivedBytes: bytes, verifying: voice.verifyingModels)
                    .tint(PeekTheme.accent)
                    .padding(.bottom, 8)
            } else if !voice.modelsReady {
                Button(store.text("Use mobile data…", "မိုဘိုင်းဒေတာ သုံးမည်…")) { confirmCellular = true }
                    .confirmationDialog(store.text("Download 1.1 GB using mobile data?", "မိုဘိုင်းဒေတာနဲ့ 1.1 GB ဒေါင်းလုဒ်လုပ်မလား"), isPresented: $confirmCellular, titleVisibility: .visible) {
                        Button(store.text("Download with mobile data", "မိုဘိုင်းဒေတာဖြင့် ဒေါင်းလုဒ်မည်")) {
                            voice.downloadModels(allowCellular: true)
                        }
                    }
            }
            if case let .failed(message) = voice.transfer {
                Label(message, systemImage: "exclamationmark.circle").font(.footnote).foregroundStyle(PeekTheme.coralText)
            }
            Toggle(isOn: $store.cloudVoice) { Label(store.text("Interpret recognized words", "မှတ်မိသော စကားလုံးများကို အဓိပ္ပာယ်ဖော်မည်"), systemImage: "mic") }
        } header: { PreferenceHeading(title: store.text("Voice", "အသံ")) }
        footer: {
            Text(store.text("Audio stays on your iPhone. Sending recognized words to AI requires your consent.",
                            "အသံက ဒီဖုန်းမှာပဲ ရှိပါတယ်။ မှတ်မိသော စကားလုံးများကို AI ထံ ပို့ရန် သင့်ခွင့်ပြုချက် လိုပါတယ်။"))
        }
        .listRowBackground(Color.clear)
        .listRowSeparatorTint(PeekTheme.line)
        .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 6, trailing: 20))
    }

    private var status: String {
        if voice.transferredBytes != nil {
            return store.text("Setting up", "ထည့်သွင်းနေသည်")
        }
        if voice.state == .recording || voice.state == .transcribing {
            return store.text("In use", "သုံးနေသည်")
        }
        return voice.modelsReady ? voice.downloadSizeText + store.text(" on this iPhone", " ဒီဖုန်းထဲတွင်") :
            store.text("Not installed", "မထည့်သွင်းရသေးပါ") + " · " + voice.downloadSizeText
    }
}

private struct DeleteAccountView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var confirm = false
    @State private var confirmingOwner: String?
    @State private var error: String?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(store.text("Delete your Pocket Peek account", "Pocket Peek အကောင့်ဖျက်မည်"))
                    .font(store.journalFont(.title, weight: .bold)).accessibilityAddTraits(.isHeader)
                Text(store.text("This permanently deletes your entries, budgets and categories. Other accounts on this iPhone are kept.", "ဒီအကောင့်ရဲ့ စာရင်း၊ ဘတ်ဂျက်နဲ့ အမျိုးအစားတွေကို အပြီးဖျက်ပါမည်။ ဒီဖုန်းရှိ အခြားအကောင့်တွေကို ဆက်ထားပါမည်။"))
                    .foregroundStyle(PeekTheme.muted)
                if let user = store.session?.user {
                    HStack(spacing: 14) {
                        BrandMark(size: 36)
                        VStack(alignment: .leading, spacing: 3) {
                            if let name = user.fullName, !name.isEmpty { Text(name).font(.headline) }
                            Text(user.email).font(.subheadline)
                        }
                    }
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .background(PeekTheme.wash, in: RoundedRectangle(cornerRadius: 18))
                    .accessibilityElement(children: .combine)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(store.text("Current password", "လက်ရှိစကားဝှက်")).font(.subheadline.weight(.semibold)).accessibilityHidden(true)
                    SecureField(store.text("Current password", "လက်ရှိစကားဝှက်"), text: $password)
                        .textContentType(.password)
                        .padding(.horizontal, 14).frame(minHeight: 52)
                        .background(PeekTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(PeekTheme.outline) }
                }
                Label(store.text("Account deletion cannot be undone.", "အကောင့်ဖျက်ပြီးပါက ပြန်လည်ရယူနိုင်မည် မဟုတ်ပါ။"), systemImage: "exclamationmark.triangle")
                    .font(.subheadline).foregroundStyle(PeekTheme.coralText)
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(PeekTheme.chartCoral.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                if let error { Text(error).foregroundStyle(PeekTheme.coralText) }
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            .frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
        .disabled(store.deleting)
        .background(PeekTheme.ground)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            Button(role: .destructive) {
                confirmingOwner = store.session?.user.id
                confirm = confirmingOwner != nil
            } label: {
                Group {
                    if store.deleting { ProgressView().accessibilityLabel(store.text("Deleting account", "အကောင့်ဖျက်နေသည်")) }
                    else { Text(store.text("Delete account permanently", "အကောင့် အပြီးဖျက်မည်")) }
                }
                .font(.headline).frame(maxWidth: .infinity, minHeight: 49)
            }
            .buttonStyle(.borderedProminent).tint(PeekTheme.coralText)
            .disabled(password.isEmpty || store.deleting || store.isDemo)
            .padding(.horizontal, 20).padding(.vertical, 10)
            .frame(maxWidth: 560).frame(maxWidth: .infinity).background(PeekTheme.ground)
        }
        .navigationTitle(store.text("Delete account", "အကောင့်ဖျက်မည်"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(store.text("Cancel", "မလုပ်တော့ပါ")) { dismiss() }
                    .disabled(store.deleting)
            }
        }
        .confirmationDialog(store.text("Permanently delete this account?", "ဒီအကောင့်ကို အပြီးဖျက်မလား"), isPresented: $confirm, titleVisibility: .visible) {
            Button(store.text("Delete account permanently", "အကောင့် အပြီးဖျက်မည်"), role: .destructive) {
                guard let owner = confirmingOwner else { return }
                Task {
                    guard store.session?.user.id == owner else { return }
                    do {
                        try await store.deleteAccount(password: password)
                        password = ""
                    } catch { self.error = error.localizedDescription }
                }
            }
        }.interactiveDismissDisabled(store.deleting)
    }
}
