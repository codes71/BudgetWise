import SwiftUI

struct AuthView: View {
    var relogin = false
    var reauthenticating = false

    var body: some View {
        if relogin {
            AccountForm(registering: false, isModal: true, reauthenticating: reauthenticating)
        } else {
            NavigationStack { WelcomeView() }
        }
    }
}

private struct WelcomeView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: 12)
                    VStack(alignment: .leading, spacing: 20) {
                        BrandMark(size: 76)
                        Text("Pocket Peek")
                            .font(store.ledgerFont(size: 42, weight: .heavy, relativeTo: .largeTitle))
                            .foregroundStyle(PeekTheme.ink)
                            .accessibilityAddTraits(.isHeader)
                        Text(store.text("Your personal ledger", "သင့်ကိုယ်ပိုင် ငွေစာရင်း"))
                            .font(.title3.weight(.semibold)).foregroundStyle(PeekTheme.ink)
                    }
                    .padding(.horizontal, 22).padding(.vertical, 25)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(PeekTheme.wash, in: RoundedRectangle(cornerRadius: 24))
                    VStack(alignment: .leading, spacing: 16) {
                        feature("square.and.pencil", store.text("Track income and expenses", "ဝင်ငွေနဲ့ အသုံးစရိတ် မှတ်ပါ"),
                                store.text("Add entries even when you’re offline.", "အင်တာနက်မရှိလည်း ငွေစာရင်း ထည့်နိုင်ပါတယ်။"))
                        Divider()
                        feature("text.viewfinder", store.text("Scan or speak", "ပြေစာဖတ်ပါ သို့မဟုတ် အသံဖြင့်ထည့်ပါ"),
                                store.text("Scan a receipt or record an entry in Burmese.", "ပြေစာဖတ်ပါ သို့မဟုတ် မြန်မာလို ပြောပြီး မှတ်ပါ။"))
                        Divider()
                    }.padding(.vertical, 18)
                    Spacer(minLength: 20)
                    VStack(spacing: 10) {
                        NavigationLink { AccountForm(registering: true) } label: {
                            Text(store.text("Create account", "အကောင့်ဖွင့်မည်")).frame(maxWidth: .infinity)
                        }.buttonStyle(PeekButtonStyle())
                        NavigationLink { AccountForm(registering: false) } label: {
                            Text(store.text("Sign in", "အကောင့်ဝင်မည်")).frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .font(.headline)
                        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(PeekTheme.outline) }
                    }
                }
                .padding(.horizontal, 20).padding(.bottom, 12)
                .frame(maxWidth: 500).frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .leading)
            }
        }
        .background(PeekTheme.ground)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { LanguageMenu() }
        }
    }

    private func feature(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: symbol).font(.title2).foregroundStyle(PeekTheme.accent)
                .frame(width: 30, height: 36).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }.accessibilityElement(children: .combine)
    }
}

private struct LanguageMenu: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        Menu {
            Picker(store.text("Language", "ဘာသာစကား"), selection: $store.language) {
                Text("English").tag("en")
                Text("မြန်မာ").tag("my")
            }
        } label: {
            Label(store.language == "my" ? "မြန်မာ" : "English", systemImage: "globe")
        }
        .accessibilityLabel(store.text("Language", "ဘာသာစကား"))
        .accessibilityValue(store.language == "my" ? "မြန်မာ" : "English")
    }
}

private struct AccountForm: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?
    @State var registering: Bool
    var isModal = false
    var reauthenticating = false
    @State private var email = ""
    @State private var password = ""
    @State private var name = ""
    @State private var revealPassword = false
    @State private var error: String?
    private enum Field { case email, password, name }

    private var title: String {
        registering ? store.text("Create account", "အကောင့်ဖွင့်မည်") : store.text("Sign in", "အကောင့်ဝင်မည်")
    }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if reauthenticating {
                        Text(store.text("Sign in again", "ပြန်လည်အကောင့်ဝင်ပါ"))
                            .font(store.journalFont(.title, weight: .bold)).accessibilityAddTraits(.isHeader)
                    }
                    accountField(store.text("Email", "အီးမေးလ်")) {
                        TextField("name@example.com", text: $email)
                            .textContentType(.emailAddress).keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .focused($focus, equals: .email).submitLabel(.next).onSubmit { focus = .password }
                            .accessibilityLabel(store.text("Email", "အီးမေးလ်")).accessibilityIdentifier("auth-email")
                    }
                    accountField(store.text("Password", "စကားဝှက်")) {
                        HStack {
                            Group {
                                if revealPassword { TextField("", text: $password) }
                                else { SecureField("", text: $password) }
                            }
                            .textContentType(registering ? .newPassword : .password)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .focused($focus, equals: .password).submitLabel(.go).onSubmit(submit)
                            .accessibilityLabel(store.text("Password", "စကားဝှက်")).accessibilityIdentifier("auth-password")
                            Button { revealPassword.toggle() } label: {
                                Image(systemName: revealPassword ? "eye.slash" : "eye")
                                    .foregroundStyle(PeekTheme.muted).frame(minWidth: 44, minHeight: 44)
                            }
                            .accessibilityLabel(revealPassword ? store.text("Hide password", "စကားဝှက် ဖျောက်မည်") : store.text("Show password", "စကားဝှက် ပြမည်"))
                        }
                    }
                    Text(registering ? store.text("Use at least 6 characters.", "စကားဝှက်တွင် အနည်းဆုံး စာလုံး ၆ လုံး သုံးပါ။") : store.text("Sync your entries across devices.", "စက်များကြား ငွေစာရင်း ချိတ်ဆက်ပါ။"))
                        .font(.subheadline).foregroundStyle(PeekTheme.muted)
                    if registering {
                        accountField(store.text("Name (optional)", "နာမည် (စိတ်ကြိုက်)")) {
                            TextField("", text: $name).textContentType(.name).focused($focus, equals: .name)
                                .accessibilityLabel(store.text("Name (optional)", "နာမည် (စိတ်ကြိုက်)"))
                        }
                    }
                    if let error {
                        Label(error, systemImage: "exclamationmark.circle")
                            .font(.subheadline).foregroundStyle(PeekTheme.coralText)
                            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                            .background(PeekTheme.chartCoral.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                    }
                    if !store.accounts.isEmpty && !isModal {
                        savedAccounts
                    }
                    Spacer(minLength: 16)
                    actions
                }
                .padding(.horizontal, 20).padding(.vertical, 12)
                .frame(maxWidth: 500)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
        }
        .background(PeekTheme.ground).foregroundStyle(PeekTheme.ink)
        .disabled(store.signingIn)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isModal {
                ToolbarItem(placement: .cancellationAction) {
                    Button(store.text("Cancel", "မလုပ်တော့ပါ")) { dismiss() }.disabled(store.signingIn)
                }
            }
            ToolbarItem(placement: .topBarTrailing) { LanguageMenu() }
        }
        .onAppear { if reauthenticating, email.isEmpty { email = store.session?.user.email ?? "" } }
    }

    private func accountField<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(label).font(.subheadline.weight(.semibold)).accessibilityHidden(true)
            content()
                .padding(.horizontal, 14).padding(.vertical, 4)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .background(PeekTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(PeekTheme.outline) }
        }
    }

    private var savedAccounts: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(store.text("Accounts on this iPhone", "ဒီဖုန်းရှိ အကောင့်များ"))
                .font(.headline).accessibilityAddTraits(.isHeader)
            ForEach(store.accounts, id: \.user.id) { grant in
                Button {
                    Task {
                        do { try await store.activate(grant) }
                        catch { self.error = error.localizedDescription }
                    }
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "person").foregroundStyle(PeekTheme.accent)
                        VStack(alignment: .leading, spacing: 3) {
                            if let fullName = grant.user.fullName, !fullName.isEmpty { Text(fullName).font(.headline) }
                            Text(grant.user.email).font(.subheadline)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption)
                    }
                    .frame(minHeight: 48).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Divider()
            }
        }
    }

    private var actions: some View {
        VStack(spacing: 4) {
            Button(action: submit) {
                HStack {
                    if store.signingIn { ProgressView().tint(.white) }
                    Text(title)
                }
            }.buttonStyle(PeekButtonStyle())
            if !reauthenticating {
                Button {
                    registering.toggle()
                    password = ""
                    revealPassword = false
                    error = nil
                    focus = nil
                } label: {
                    Text(registering ? store.text("Sign in to an existing account", "ရှိပြီးသား အကောင့်နဲ့ ဝင်မည်") : store.text("Create a new account", "အကောင့်အသစ် ဖွင့်မည်"))
                        .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            Link(store.text("Privacy policy", "ကိုယ်ရေးအချက်အလက်မူဝါဒ"), destination: URL(string: "https://budgetwis3.vercel.app/privacy")!)
                .font(.footnote).foregroundStyle(PeekTheme.muted).frame(minHeight: 44)
        }
    }

    private func submit() {
        guard !store.signingIn else { return }
        error = nil
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !address.isEmpty, !password.isEmpty else {
            error = store.text("Enter your email and password.", "အီးမေးလ်နဲ့ စကားဝှက်ထည့်ပါ။")
            focus = address.isEmpty ? .email : .password
            return
        }
        focus = nil
        Task {
            do {
                try await store.authenticate(email: address, password: password, name: name, registering: registering)
                password = ""
                if isModal { dismiss() }
            } catch { self.error = error.localizedDescription }
        }
    }
}
