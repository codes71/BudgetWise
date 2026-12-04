import SwiftUI
import PocketPeekCore

/// 02 Create account and 03 Sign in: one form that switches between the two.
///
/// Behaviour ported from the old `AccountForm`: `store.authenticate`, the empty-field check, the server's own
/// error text shown inline, the busy state, the accounts already on this iPhone, and the reauthentication sheet.
struct AccountFormScreen: View {
    private enum Field: Hashable { case name, email, password }

    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @FocusState private var focus: Field?
    @State private var registering: Bool
    private let isModal: Bool
    private let reauthenticating: Bool
    @State private var reauthenticationUser: User?
    @State private var email = ""
    @State private var password = ""
    @State private var name = ""
    @State private var revealPassword = false
    @State private var error: String?

    init(registering: Bool, isModal: Bool = false, reauthenticating: Bool = false) {
        _registering = State(initialValue: registering)
        self.isModal = isModal
        self.reauthenticating = reauthenticating
    }

    private var actionTitle: String {
        registering ? store.text("Create account", "အကောင့်ဖွင့်မည်") : store.text("Sign in", "အကောင့်ဝင်မည်")
    }

    private var heading: String {
        if reauthenticating { return store.text("Sign in again", "ပြန်လည်အကောင့်ဝင်ပါ") }
        return registering ? store.text("Create your account", "သင့်အကောင့် ဖွင့်ပါ")
                           : store.text("Welcome back", "ပြန်လည်ကြိုဆိုပါတယ်")
    }

    private var summary: String {
        if reauthenticating {
            return store.text("Session expired. Sign in to sync.", "ပြန်ဝင်ပြီး ငွေစာရင်းကို ချိတ်ဆက်ပါ")
        }
        return registering
            ? store.text("Your entries sync to this account, so they follow you to any device.",
                         "သင့်စာရင်းတွေကို ဒီအကောင့်နဲ့ ချိတ်ဆက်ထားလို့ ဘယ်စက်မှာမဆို ကြည့်နိုင်ပါတယ်။")
            : store.text("Sign in to sync your entries across devices.", "စက်များကြား ငွေစာရင်း ချိတ်ဆက်ပါ။")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                VStack(alignment: .leading, spacing: 10) {
                    fields
                    if registering {
                        Text(store.text("Use at least 6 characters. Your name is optional.",
                                        "စကားဝှက်တွင် အနည်းဆုံး စာလုံး ၆ လုံး သုံးပါ။ နာမည် မထည့်လည်း ရပါတယ်။"))
                            .ppText(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 4)
                    }
                    if let error {
                        Text(error)
                            .ppText(.secondary, color: PP.Color.clay, burmese: error.hasMyanmarScript ? true : nil)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 4)
                            .padding(.top, 2)
                            .accessibilityIdentifier("auth-error")
                    }
                    if !store.accounts.isEmpty && !isModal {
                        savedAccounts.padding(.top, PP.Space.m)
                    }
                    if typeSize.isAccessibilitySize {
                        secondaryActions.padding(.top, PP.Space.s)
                    }
                }
                .padding(.horizontal, PP.Space.screen)
            }
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .ppScrollBottomPadding()
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .modifier(FormNavBar(isModal: isModal, cancelTitle: store.text("Cancel", "မလုပ်တော့ပါ")))
        .disabled(store.signingIn)
        .interactiveDismissDisabled(store.signingIn)
        .onAppear(perform: prepare)
        .onChange(of: error) { _, message in
            if let message { AccessibilityNotification.Announcement(message).post() }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: PP.Space.s) {
            Text(heading).ppText(.largeTitle)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .dynamicTypeSize(...DynamicTypeSize.accessibility3)
            Text(summary).ppText(.body, color: PP.Color.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, PP.Space.screenText)
        .padding(.top, PP.Space.l)
        .padding(.bottom, PP.Space.xxl)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Fields

    private var fields: some View {
        PPCard {
            if registering {
                AuthFieldRow(store.text("Name", "နာမည်")) {
                    TextField("", text: $name,
                              prompt: Text(store.text("Optional", "စိတ်ကြိုက်")).foregroundStyle(PP.Color.muted))
                        .ppText(.body, burmese: name.hasMyanmarScript ? true : nil)
                        .textContentType(.name)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .name)
                        .submitLabel(.next)
                        .onSubmit { focus = .email }
                        .frame(minHeight: PP.Size.touch)
                        .accessibilityLabel(store.text("Name (optional)", "နာမည် (စိတ်ကြိုက်)"))
                        .accessibilityIdentifier("auth-name")
                }
                .contentShape(Rectangle())
                .onTapGesture { focus = .name }
            }
            AuthFieldRow(store.text("Email", "အီးမေးလ်")) {
                if reauthenticating {
                    let address = reauthenticationUser?.email ?? ""
                    Text(verbatim: address)
                        .ppText(.body, burmese: false)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(minHeight: PP.Size.touch, alignment: .leading)
                        .accessibilityLabel(store.text("Email, \(address)", "အီးမေးလ်၊ \(address)"))
                        .accessibilityIdentifier("auth-email")
                } else {
                    TextField("", text: $email, prompt: Text(verbatim: "name@example.com").foregroundStyle(PP.Color.muted))
                        .ppText(.body, burmese: false)
                        // `.username` lets iOS offer the saved login and pair it with the password field.
                        .textContentType(registering ? .emailAddress : .username)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .email)
                        .submitLabel(.next)
                        .onSubmit { focus = .password }
                        .frame(minHeight: PP.Size.touch)
                        .accessibilityLabel(store.text("Email", "အီးမေးလ်"))
                        .accessibilityIdentifier("auth-email")
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { focus = reauthenticating ? .password : .email }
            AuthFieldRow(store.text("Password", "စကားဝှက်"), showsDivider: false) {
                Group {
                    if revealPassword { TextField("", text: $password) } else { SecureField("", text: $password) }
                }
                .ppText(.body, burmese: false)
                .textContentType(registering ? .newPassword : .password)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focus, equals: .password)
                .submitLabel(.go)
                .onSubmit(submit)
                .frame(minHeight: PP.Size.touch)
                .accessibilityLabel(store.text("Password", "စကားဝှက်"))
                .accessibilityIdentifier("auth-password")
            } trailing: {
                Button(action: toggleReveal) {
                    Image(systemName: revealPassword ? "eye.slash" : "eye")
                        .font(.system(size: 18, weight: .regular))
                        .foregroundStyle(PP.Color.muted)
                        .frame(width: PP.Size.touch, height: PP.Size.touch, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(revealPassword ? store.text("Hide password", "စကားဝှက် ဖျောက်မည်")
                                                   : store.text("Show password", "စကားဝှက် ပြမည်"))
            }
        }
    }

    /// Swapping the secure field for a plain one drops focus: hand it back so the keyboard stays up.
    private func toggleReveal() {
        let wasFocused = focus == .password
        revealPassword.toggle()
        if wasFocused { DispatchQueue.main.async { focus = .password } }
    }

    // MARK: Accounts on this iPhone

    private var savedAccounts: some View {
        VStack(alignment: .leading, spacing: PP.Space.s) {
            MonoLabel(store.text("Accounts on this iPhone", "ဒီဖုန်းရှိ အကောင့်များ"))
                .padding(.horizontal, 4)
                .accessibilityAddTraits(.isHeader)
            PPCard {
                ForEach(Array(store.accounts.enumerated()), id: \.element.user.id) { index, grant in
                    Button {
                        Task {
                            do { try await store.activate(grant) }
                            catch { self.error = error.localizedDescription }
                        }
                    } label: {
                        VStack(spacing: 0) {
                            HStack(spacing: PP.Space.m) {
                                CategoryIconTile(systemImage: "person")
                                VStack(alignment: .leading, spacing: 2) {
                                    if let fullName = grant.user.fullName, !fullName.isEmpty {
                                        Text(fullName)
                                            .ppText(.body, burmese: fullName.hasMyanmarScript ? true : nil)
                                            .lineLimit(2)
                                    }
                                    Text(grant.user.email).ppText(.secondary, burmese: false)
                                        .lineLimit(1).truncationMode(.middle)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(PP.Color.muted)
                                    .accessibilityHidden(true)
                            }
                            .padding(.vertical, 10)
                            .frame(minHeight: PP.Size.entryRow)
                            if index < store.accounts.count - 1 { PPDivider() }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: Actions

    private var bottomBar: some View {
        VStack(spacing: 4) {
            PrimaryButton(actionTitle, isLoading: store.signingIn, action: submit)
                .accessibilityIdentifier("auth-submit")
            if !typeSize.isAccessibilitySize { secondaryActions }
        }
        .padding(.horizontal, PP.Space.screen)
        .padding(.top, PP.Space.l)
        .padding(.bottom, 4)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(PP.Color.paper)
    }

    @ViewBuilder private var secondaryActions: some View {
        VStack(spacing: 0) {
            if !reauthenticating {
                TextButton(registering ? store.text("Sign in instead", "ရှိပြီးသား အကောင့်နဲ့ ဝင်မည်")
                                       : store.text("Create an account", "အကောင့်အသစ် ဖွင့်မည်"), action: switchMode)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("auth-switch")
            }
            // Welcome carries the policy link; a sheet opened without Welcome shows it here.
            if isModal { AuthPrivacyLink(showsSentence: false) }
        }
    }

    private func switchMode() {
        registering.toggle()
        password = ""
        revealPassword = false
        error = nil
        focus = nil
    }

    private func submit() {
        guard !store.signingIn else { return }
        error = nil
        let owner = reauthenticationUser?.id
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
        if reauthenticating {
            guard owner != nil else {
                error = store.text("Open sign-in again from the account you want to sync.", "ချိတ်ဆက်လိုသည့် အကောင့်မှ အကောင့်ဝင်ရန် ပြန်ဖွင့်ပါ။")
                return
            }
            guard !password.isEmpty else {
                error = store.text("Enter your password.", "စကားဝှက် ထည့်ပါ။")
                focus = .password
                return
            }
        } else if address.isEmpty || password.isEmpty {
            error = store.text("Enter your email and password.", "အီးမေးလ်နဲ့ စကားဝှက်ထည့်ပါ။")
            focus = address.isEmpty ? .email : .password
            return
        }
        focus = nil
        let enteredPassword = password
        Task {
            do {
                if let owner {
                    try await store.reauthenticate(owner: owner, password: enteredPassword)
                } else {
                    try await store.authenticate(email: address, password: enteredPassword, name: name, registering: registering)
                }
                password = ""
                if isModal { dismiss() }
            } catch { self.error = error.localizedDescription }
        }
    }

    private func prepare() {
        if reauthenticating, reauthenticationUser == nil { reauthenticationUser = store.session?.user }
        #if DEBUG
        applyDebugFixture()
        #endif
    }

    #if DEBUG
    /// `-auth-fixture long|error|busy|keyboard|reveal`: states for visual checks that cannot be reached without taps.
    private func applyDebugFixture() {
        let arguments = ProcessInfo.processInfo.arguments
        guard store.isDesignLab, let index = arguments.firstIndex(of: "-auth-fixture"), index + 1 < arguments.count else { return }
        switch arguments[index + 1] {
        case "long":
            name = "Thiri Aung Kyaw Zin Htet Myat Noe Phyu Sin Thandar Win Maung Maung Soe"
            email = "thiri.aung.kyaw.zin.htet.myat.noe.phyu.sin.thandar@a-very-long-company-domain-name.example.com.mm"
            password = "correct horse battery staple and then some more"
            revealPassword = true
        case "error":
            email = "thiri.aung@gmail.com"
            password = "wrong-password"
            submit()
        case "busy":
            email = "thiri.aung@gmail.com"
            password = "password"
            store.signingIn = true
        case "keyboard":
            email = "thiri.aung@gmail.com"
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { focus = .password }
        case "reveal":
            email = "thiri.aung@gmail.com"
            password = "kyat-1250000"
            revealPassword = true
        default: break
        }
    }
    #endif
}

/// Back chevron on the pushed form, "Cancel" on the sheet. The language switch sits on the right of both.
private struct FormNavBar: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    let isModal: Bool
    let cancelTitle: String

    func body(content: Content) -> some View {
        if isModal {
            content.ppSheetNavBar("", cancelTitle: cancelTitle, onCancel: { dismiss() }) { AuthLanguageMenu() }
        } else {
            content.ppPushedNavBar("") { AuthLanguageMenu() }
        }
    }
}

#Preview { NavigationStack { AccountFormScreen(registering: true) } }
