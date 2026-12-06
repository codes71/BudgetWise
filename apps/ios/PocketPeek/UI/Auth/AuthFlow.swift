import SwiftUI
import PocketPeekCore

/// 01 Welcome, 02 Create account, 03 Sign in.
///
/// Signed out: Welcome, with the account form pushed on top. `relogin` or `reauthenticating`: the sign-in form
/// alone, as a sheet with Cancel (the session expired, or the account already lives on this iPhone).
struct AuthFlow: View {
    /// The page the flow opens on. The debug gallery uses it to show one page directly.
    enum Page: Hashable { case welcome, createAccount, signIn }

    /// The account already exists on this iPhone: skip Welcome and open Sign in.
    private let relogin: Bool
    /// Presented as a sheet because the session expired (`store.requiresSignIn`): signing in keeps the
    /// current account, and the sheet dismisses itself on success.
    private let reauthenticating: Bool
    @State private var path: [Page]

    init(relogin: Bool = false, reauthenticating: Bool = false, start: Page = .welcome) {
        self.relogin = relogin
        self.reauthenticating = reauthenticating
        _path = State(initialValue: start == .welcome ? [] : [start])
    }

    var body: some View {
        if relogin || reauthenticating {
            AccountFormScreen(registering: false, isModal: true, reauthenticating: reauthenticating)
        } else {
            NavigationStack(path: $path) {
                WelcomeScreen { path = [$0] }
                    .toolbar(.hidden, for: .navigationBar)
                    .navigationDestination(for: Page.self) { page in
                        AccountFormScreen(registering: page == .createAccount)
                    }
            }
        }
    }
}

#Preview { AuthFlow() }
