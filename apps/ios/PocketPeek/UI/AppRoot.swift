import SwiftUI
import PocketPeekCore

/// The launch gate. Not ready: a quiet launch view. No session: Auth. New account: Onboarding. Else the main shell.
struct AppRoot: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var router = AppRouter()
    #if DEBUG
    @State private var checkedDownloadArgument = false
    #endif

    var body: some View {
        content
            .tint(PP.Color.forest)
            .preferredColorScheme(.light)
            .environmentObject(router)
            .environment(\.timeZone, TimeZone(identifier: "Asia/Yangon") ?? .current)
            .environment(\.locale, store.displayLocale)
            .environment(\.calendar, Calendar(identifier: .gregorian))
            .background(PP.Color.paper.ignoresSafeArea())
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await store.sync(automatic: true) } }
            }
            .onChange(of: store.session?.user.id) { _, _ in router.reset() }
            #if DEBUG
            .onChange(of: store.ready && scenePhase == .active, initial: true) { _, ready in
                guard ready, !checkedDownloadArgument, !store.isDemo else { return }
                checkedDownloadArgument = true
                if ProcessInfo.processInfo.arguments.contains("-download-voice-models") {
                    store.voice.downloadModels()
                }
            }
            #endif
            .onOpenURL { url in
                if url.scheme == "pocketpeek", url.host == "budgets" { router.tab = .budgets }
            }
            .task(id: store.session?.user.id) {
                guard store.session != nil else { return }
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(45)) } catch { return }
                    await store.sync(automatic: true)
                }
            }
    }

    @ViewBuilder private var content: some View {
        if !store.ready {
            LaunchView()
        } else {
            #if DEBUG
            if let screen = DebugGallery.requestedScreen {
                DebugGalleryHost(screen: screen)
            } else {
                gate
            }
            #else
            gate
            #endif
        }
    }

    @ViewBuilder private var gate: some View {
        if store.session == nil {
            AuthFlow().ppErrorBanner()
        } else if store.needsOnboarding {
            OnboardingFlow().id(store.session?.user.id).ppErrorBanner()
        } else {
            MainShell(router: router).id(store.session?.user.id)
        }
    }
}

/// Shown while local services start. Quiet on purpose: the app is usually ready within a frame or two.
struct LaunchView: View {
    var body: some View {
        Text("Pocket Peek")
            .ppText(.sectionHeading, color: PP.Color.forest)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(PP.Color.paper.ignoresSafeArea())
    }
}

/// The signed-in app: one `NavigationStack` per tab under the floating tab bar, with the app's sheets and banners.
struct MainShell: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var router: AppRouter

    var body: some View {
        TabView(selection: $router.tab) {
            NavigationStack(path: $router.homePath) {
                OverviewScreen()
                    .toolbar(.hidden, for: .navigationBar)
                    .navigationDestination(for: AppRoute.self) { destination($0) }
            }
            .toolbar(.hidden, for: .tabBar)
            .tag(AppTab.home)

            NavigationStack(path: $router.budgetsPath) {
                BudgetsScreen()
                    .toolbar(.hidden, for: .navigationBar)
                    .navigationDestination(for: AppRoute.self) { destination($0) }
            }
            .toolbar(.hidden, for: .tabBar)
            .tag(AppTab.budgets)
        }
        .background(PP.Color.paper.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomChrome }
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: router.showsTabBar)
        .sheet(item: $router.sheet) { sheet in
            sheetContent(sheet)
                .environmentObject(store)
                .environmentObject(router)
                .ppErrorBanner()
        }
        .onChange(of: store.reminderMonth, initial: true) { _, _ in openReminderMonth() }
    }

    /// Banners sit above the tab bar; the bar leaves on pushed screens and the banners stay.
    private var bottomChrome: some View {
        VStack(spacing: 0) {
            GlobalBanners(onSignIn: { router.present(.reauthenticate) })
            if router.showsTabBar {
                PPTabBar(selection: Binding(get: { router.tab }, set: { router.select($0) }),
                         homeTitle: store.text("Home", "ပင်မ"),
                         budgetsTitle: store.text("Budgets", "ဘတ်ဂျက်"),
                         addLabel: store.text("New entry", "စာရင်းထည့်"),
                         onAdd: { router.addEntry(.chooser) })
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .background(PP.Color.paper)
    }

    @ViewBuilder private func destination(_ route: AppRoute) -> some View {
        switch route {
        case .settings: SettingsScreen()
        case .deleteAccount: DeleteAccountScreen()
        case let .balanceBreakdown(month): BalanceBreakdownScreen(month: month)
        case let .allEntries(month): AllEntriesScreen(month: month)
        case let .receipt(id): ReceiptDetailScreen(receiptID: id)
        case let .categoryEntries(month, category): CategoryEntriesScreen(month: month, category: category)
        }
    }

    @ViewBuilder private func sheetContent(_ sheet: AppSheet) -> some View {
        switch sheet {
        case let .addEntry(mode, editing, initialType):
            AddEntryFlow(mode: mode, editing: editing, initialType: initialType)
        case let .chooseMonth(tab):
            ChooseMonthSheet(selection: tab == .home ? $router.homeMonth : $router.budgetsMonth)
                .presentationBackground(PP.Color.paper)
        case let .planEditor(month, startingCategory):
            PlanEditorSheet(month: month, startingCategory: startingCategory)
                .presentationBackground(PP.Color.paper)
        case let .monthEndCheck(month):
            MonthEndCheckSheet(month: month)
                .presentationBackground(PP.Color.paper)
        case .reauthenticate:
            AuthFlow(relogin: true, reauthenticating: true)
                .presentationBackground(PP.Color.paper)
        }
    }

    /// A tapped month-end reminder opens Budgets on that month with the check on top.
    private func openReminderMonth() {
        guard let month = store.reminderMonth else { return }
        store.reminderMonth = nil
        guard Finance.validMonth(month) else { return }
        router.tab = .budgets
        router.budgetsPath = []
        router.budgetsMonth = month
        if month < Finance.month() { router.present(.monthEndCheck(month: month)) }
    }
}

/// The app-wide message strips: error, notice, offline, expired session and undo, newest need first.
struct GlobalBanners: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let onSignIn: () -> Void

    var body: some View {
        let offline = store.isOffline && !store.isDemo
        let visible = store.error != nil || store.notice != nil || offline || store.requiresSignIn
            || store.canUndo || store.entrySaveNotice != nil
        VStack(spacing: PP.Space.s) {
            if let error = store.error {
                Banner(.error, message: error, onDismiss: { store.error = nil })
            }
            if store.requiresSignIn {
                Banner(.notice, message: store.text("Session expired. Sign in to sync.", "ပြန်ဝင်ပြီး ငွေစာရင်းကို ချိတ်ဆက်ပါ"),
                       actionTitle: store.text("Sign in", "အကောင့်ဝင်ရန်"), action: onSignIn)
            } else if let notice = store.notice {
                Banner(.notice, message: notice, onDismiss: { store.notice = nil })
            } else if offline {
                Banner(.offline, message: store.text("Offline. Entries stay on this iPhone.", "လိုင်းမရှိပါ။ စာရင်းတွေကို ဒီဖုန်းမှာ သိမ်းထားပါတယ်။"))
            }
            if store.canUndo {
                Banner(.undo, message: store.text("Entry deleted", "ဖျက်ပြီးပါပြီ"),
                       actionTitle: store.text("Undo", "ပြန်ယူမည်"), action: { Task { await store.undo() } })
            }
            if let saved = store.entrySaveNotice {
                Banner(.success, message: saved.title, actionTitle: store.text("Undo", "ပြန်ယူမည်"), action: {
                    Task { await store.undoEntrySave(id: saved.id) }
                })
                .accessibilityIdentifier("entry-save-feedback")
            }
        }
        .padding(.horizontal, visible ? PP.Space.screen : 0)
        .padding(.top, visible ? PP.Space.s : 0)
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: visible)
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: store.canUndo)
        .onChange(of: store.error) { _, error in
            if let error { AccessibilityNotification.Announcement(error).post() }
        }
        .onChange(of: store.entrySaveNotice?.id) { _, _ in
            if let saved = store.entrySaveNotice { AccessibilityNotification.Announcement(saved.title).post() }
        }
    }
}

private struct ErrorBannerModifier: ViewModifier {
    @EnvironmentObject private var store: AppStore

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            if let error = store.error {
                Banner(.error, message: error, onDismiss: { store.error = nil })
                    .padding(.horizontal, PP.Space.screen)
                    .padding(.vertical, PP.Space.s)
                    .background(PP.Color.paper)
            }
        }
    }
}

extension View {
    /// Shows `store.error` at the bottom of a flow that the main shell's banners do not cover: Auth,
    /// Onboarding and sheets. The root already applies it to every sheet it presents; add it yourself only to
    /// a sheet that a screen presents on its own.
    func ppErrorBanner() -> some View { modifier(ErrorBannerModifier()) }
}

/// A named placeholder for a screen that is not built yet. Delete it once every stub is filled.
struct StubScreen: View {
    let name: String
    var detail: String?

    var body: some View {
        VStack(spacing: 8) {
            Text(name).ppText(.sectionHeading).multilineTextAlignment(.center)
            if let detail { Text(detail).ppText(.secondary).multilineTextAlignment(.center) }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ppScreenBackground()
    }
}
