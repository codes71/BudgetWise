import SwiftUI
import PocketPeekCore

/// 22 Delete account. Pushed from Settings (`router.push(.deleteAccount)`). Confirms with the current
/// password (`store.deleteAccount(password:)`).
struct DeleteAccountScreen: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var router: AppRouter

    @State private var password = ""
    @State private var problem: String?
    @State private var missingPassword = false
    @State private var confirming = false
    @State private var confirmingOwner: String?
    @FocusState private var passwordFocused: Bool

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: PP.Space.cardGap) {
                    VStack(alignment: .leading, spacing: PP.Space.s) {
                        Text(store.text("Delete your Pocket Peek account", "Pocket Peek အကောင့်ဖျက်မည်")).ppText(.sectionHeading)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                        Text(store.text("This permanently deletes your entries, budgets and categories. Other accounts on this iPhone are kept.",
                                        "ဒီအကောင့်ရဲ့ စာရင်း၊ ဘတ်ဂျက်နဲ့ အမျိုးအစားတွေကို အပြီးဖျက်ပါမည်။ ဒီဖုန်းရှိ အခြားအကောင့်တွေကို ဆက်ထားပါမည်။"))
                            .ppText(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, PP.Space.xs)
                    .padding(.bottom, PP.Space.xs)
                    if let user = store.session?.user {
                        SettingsIdentityCard(name: user.fullName, email: user.email)
                    }
                    removedCard
                    SettingsNotice(kind: .error,
                                   message: store.text("Account deletion cannot be undone.", "အကောင့်ဖျက်ပြီးပါက ပြန်လည်ရယူနိုင်မည် မဟုတ်ပါ။"),
                                   systemImage: "exclamationmark.triangle")
                    passwordCard.id("password")
                    if store.isDemo {
                        Text(store.text("Demo data cannot be deleted from here.", "ဒီမို နမူနာစာရင်းကို ဒီနေရာက ဖျက်လို့ မရပါ။"))
                            .ppText(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, PP.Space.xs)
                    }
                }
                .padding(.horizontal, PP.Space.screen)
                .padding(.top, PP.Space.m)
                .ppScrollBottomPadding()
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: passwordFocused) { _, focused in
                if focused { withAnimation { proxy.scrollTo("password", anchor: .center) } }
            }
            .onChange(of: problem) { _, value in
                if value != nil { withAnimation { proxy.scrollTo("password", anchor: .center) } }
            }
        }
        .ppBottomBar {
            VStack(spacing: 10) {
                DestructiveButton(store.deleting ? store.text("Deleting account", "အကောင့်ဖျက်နေသည်")
                                                 : store.text("Delete account permanently", "အကောင့် အပြီးဖျက်မည်"),
                                  filled: true, isLoading: store.deleting, action: requestDelete)
                    .disabled(store.isDemo && !forcedState)
                    .accessibilityIdentifier("delete.confirm")
                SecondaryButton(store.text("Keep my account", "အကောင့်ကို ဆက်ထားမည်")) { router.pop() }
            }
        }
        .disabled(store.deleting)
        .ppPushedNavBar(store.text("Delete account", "အကောင့်ဖျက်မည်"))
        .confirmationDialog(store.text("Permanently delete this account?", "ဒီအကောင့်ကို အပြီးဖျက်မလား"),
                            isPresented: $confirming, titleVisibility: .visible) {
            Button(store.text("Delete account permanently", "အကောင့် အပြီးဖျက်မည်"), role: .destructive) { delete() }
            Button(store.text("Cancel", "မလုပ်တော့ပါ"), role: .cancel) {}
        }
        .onChange(of: password) { _, value in
            if !value.isEmpty { missingPassword = false }
            problem = nil
        }
        .onAppear(perform: seedForGallery)
    }

    /// The designed list of what goes away, in the old screen's words: entries, budgets and categories.
    private var removedCard: some View {
        PPCard {
            MonoLabel(store.text("What is removed", "ဖျက်မည့်အရာများ"))
                .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            PPDivider()
            removedRow("list.bullet", store.text("Entries", "စာရင်းများ"), store.text("All expenses and income", "အသုံးစရိတ်နဲ့ ဝင်ငွေ အားလုံး"))
            removedRow("square.grid.2x2", store.text("Categories", "အမျိုးအစားများ"), store.text("Yours and their limits", "သင့်ကဏ္ဍတွေနဲ့ သတ်မှတ်ငွေများ"))
            removedRow("chart.pie", store.text("Budgets", "ဘတ်ဂျက်များ"), store.text("Every monthly plan", "လစဉ် အစီအစဉ်အားလုံး"))
            removedRow("person.crop.circle", store.text("Sign-in", "အကောင့်ဝင်ရန် အချက်အလက်"), store.text("Email and password", "အီးမေးလ်နဲ့ စကားဝှက်"), last: true)
        }
    }

    private func removedRow(_ symbol: String, _ title: String, _ detail: String, last: Bool = false) -> some View {
        HStack(spacing: PP.Space.m) {
            Image(systemName: symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(PP.Color.clay)
                .frame(width: 32, height: 32)
                .background(PP.Color.claySoft, in: RoundedRectangle(cornerRadius: PP.Radius.input, style: .continuous))
                .accessibilityHidden(true)
            SettingsRow(title, detail: detail, showsDivider: !last)
        }
    }

    private var passwordCard: some View {
        let invalid = missingPassword || problem != nil
        return PPCard(verticalPadding: 14) {
            VStack(alignment: .leading, spacing: PP.Space.s) {
                MonoLabel(store.text("Current password", "လက်ရှိစကားဝှက်"))
                SecureField("", text: $password)
                    .textContentType(.password)
                    .submitLabel(.done)
                    .focused($passwordFocused)
                    .ppText(.body)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 48)
                    .background(PP.Color.paper, in: RoundedRectangle(cornerRadius: PP.Radius.input, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: PP.Radius.input, style: .continuous)
                            .strokeBorder(invalid ? PP.Color.clay : passwordFocused ? PP.Color.forest : PP.Color.line,
                                          lineWidth: invalid || passwordFocused ? 1.5 : 1)
                    }
                    .accessibilityLabel(store.text("Current password", "လက်ရှိစကားဝှက်"))
                    .accessibilityIdentifier("delete.password")
                if missingPassword {
                    inlineError(store.text("Enter your current password to delete this account.", "ဒီအကောင့်ကို ဖျက်ရန် လက်ရှိစကားဝှက်ကို ထည့်ပါ။"))
                } else if let problem {
                    inlineError(problem)
                }
            }
        }
    }

    private func inlineError(_ message: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "exclamationmark.circle").font(.system(size: 14, weight: .medium)).foregroundStyle(PP.Color.clay)
                .accessibilityHidden(true)
            Text(message).ppText(.secondaryMedium, color: PP.Color.clay, burmese: message.hasMyanmarScript ? true : nil)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityIdentifier("delete.error")
    }

    /// The gallery states draw the button enabled although demo data cannot be deleted.
    private var forcedState: Bool {
        #if DEBUG
        return SettingsDebug.state.hasPrefix("delete-account-")
        #else
        return false
        #endif
    }

    private func requestDelete() {
        guard !store.deleting else { return }
        guard !password.isEmpty else {
            missingPassword = true
            problem = nil
            passwordFocused = true
            return
        }
        passwordFocused = false
        confirmingOwner = store.session?.user.id
        confirming = true
    }

    private func delete() {
        guard let owner = confirmingOwner, owner == store.session?.user.id, !password.isEmpty else { return }
        let entered = password
        problem = nil
        Task {
            do {
                try await store.deleteAccount(password: entered)
                password = ""
            } catch {
                problem = error.localizedDescription
            }
        }
    }

    private func seedForGallery() {
        #if DEBUG
        switch SettingsDebug.state {
        case "delete-account-empty": missingPassword = true
        case "delete-account-wrong":
            password = "wrong-password"
            // After the `onChange(of: password)` reset.
            DispatchQueue.main.async { problem = "The password is incorrect." }
        default: break
        }
        #endif
    }
}
