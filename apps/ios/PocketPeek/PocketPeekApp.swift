import SwiftUI
import UIKit
import PocketPeekCore

@main
struct PocketPeekApp: App {
    @UIApplicationDelegateAdaptor(PocketPeekAppDelegate.self) private var appDelegate
    var body: some Scene { WindowGroup { BootstrapView() } }
}
private final class PocketPeekAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        VoiceModelStore.handleBackgroundEvents(identifier: identifier, completionHandler: completionHandler)
    }
}

private struct BootstrapView: View {
    @State private var store: AppStore?
    @State private var failure: String?
    var body: some View {
        Group {
            if let store { AppRoot().environmentObject(store) }
            else if let failure { ContentUnavailableView("Pocket Peek could not open", systemImage: "externaldrive.badge.exclamationmark", description: Text(failure)) }
            else { PocketLoadingView() }
        }.task {
            guard store == nil, failure == nil else { return }
            do { let created = try AppStore(); store = created; await created.start() }
            catch { failure = error.localizedDescription }
        }
    }
}
enum EntryRoute: String, Identifiable {
    case add, expense, income, scan, voice
    #if DEBUG
    case receiptFixture
    #endif
    var id: String { rawValue }
}
private struct AppRoot: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var settingsOpen = false
    @State private var route: EntryRoute?
    @State private var reauthenticate = false
    #if DEBUG
    @State private var checkedDownloadArgument = false
    @State private var showedDemoFixture = false
    #endif
    var body: some View {
        Group {
            if !store.ready { PocketLoadingView() }
            else if store.session == nil { AuthView() }
            else {
                GeometryReader { proxy in
                    let wide = proxy.size.width >= 840
                    VStack(spacing: 0) {
                        if wide { navigation(wide: true) }
                        NavigationStack {
                            Group {
                                if store.selectedTab == 1 {
                                    BudgetsView(openSettings: { settingsOpen = true })
                                } else {
                                    OverviewView(wide: wide, openSettings: { settingsOpen = true },
                                                 add: { route = $0 })
                                }
                            }
                            .safeAreaInset(edge: .bottom, spacing: 0) { if !wide { navigation(wide: false) } }
                            .navigationDestination(isPresented: $settingsOpen) { SettingsView() }
                        }
                        .id(store.selectedTab)
                        .safeAreaInset(edge: .bottom, spacing: 0) {
                            notices
                        }
                    }
                }
                .sheet(item: $route) { target in
                    Group {
                        switch target {
                        case .add: AddEntryFlow()
                        case .expense: NavigationStack { TransactionEditor(isModal: true) }
                        case .income: NavigationStack { TransactionEditor(initialType: .income, isModal: true) }
                        case .scan: NavigationStack { ScanView() }
                        case .voice: NavigationStack { VoiceView(isModal: true) }
                        #if DEBUG
                        case .receiptFixture:
                            NavigationStack {
                                DraftReviewView(entries: DebugReceiptFixture.result.entries, source: .scan,
                                                owner: store.session?.user.id ?? "", receipt: DebugReceiptFixture.result,
                                                onSaved: { route = nil })
                            }
                        #endif
                        }
                    }
                    .id(store.session?.user.id)
                }
                .sheet(isPresented: $store.needsOnboarding) { OnboardingView() }
                .sheet(isPresented: $reauthenticate) { NavigationStack { AuthView(relogin: true, reauthenticating: true) } }
                .id(store.session?.user.id)
            }
        }
        .tint(PeekTheme.accent)
        .environment(\.timeZone, TimeZone(identifier: "Asia/Yangon")!)
        .environment(\.locale, store.displayLocale)
        .environment(\.calendar, Calendar(identifier: .gregorian))
        .font(store.journalFont(.body))
        .background(PeekTheme.ground)
        .alert(store.text("Please check", "စစ်ဆေးပေးပါ"), isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) { Button("OK") { store.error = nil } } message: { Text(store.error ?? "") }
        .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await store.sync(automatic: true) } } }
        #if DEBUG
        .onChange(of: store.ready && scenePhase == .active, initial: true) { _, ready in
            guard ready, !checkedDownloadArgument, !store.isDemo else { return }
            checkedDownloadArgument = true
            if ProcessInfo.processInfo.arguments.contains("-download-voice-models") {
                store.voice.downloadModels()
            }
        }
        #endif
        .onOpenURL { url in if url.scheme == "pocketpeek", url.host == "budgets" { store.selectedTab = 1 } }
        .task(id: store.session?.user.id) {
            #if DEBUG
            if store.isDemo, store.session != nil, !showedDemoFixture {
                showedDemoFixture = true
                if ProcessInfo.processInfo.arguments.contains("-receipt-fixture") { route = .receiptFixture }
                else if ProcessInfo.processInfo.arguments.contains("-onboarding-fixture") { store.needsOnboarding = true }
            }
            #endif
            while !Task.isCancelled && store.session != nil {
                try? await Task.sleep(for: .seconds(45))
                guard !Task.isCancelled else { return }; await store.sync(automatic: true)
            }
        }
    }
    @Environment(\.dynamicTypeSize) private var typeSize
    private func navigation(wide: Bool) -> some View {
        VStack(spacing: 0) {
            if !wide { Divider() }
            HStack(spacing: 8) {
                if wide {
                    BrandMark(size: 28)
                    Text("Pocket Peek").font(store.journalFont(.headline, weight: .bold))
                    Spacer()
                }
                tab(0, title: store.text("Transactions", "ငွေစာရင်း"), image: "PocketTransactions", wide: wide)
                tab(1, title: store.text("Budgets", "ဘတ်ဂျက်"), image: "PocketBudget", wide: wide)
                if wide {
                    Spacer()
                    Button { settingsOpen = true } label: {
                        Image("PocketSettings").resizable().scaledToFit().frame(width: 21, height: 21)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(store.text("Settings", "ဆက်တင်"))
                    .accessibilityIdentifier("tablet-settings")
                }
                Button { route = .add } label: {
                    Group {
                        if typeSize.isAccessibilitySize {
                            Image(systemName: "plus").font(.system(size: 24, weight: .semibold))
                                .frame(minWidth: 56)
                        } else {
                            Label(store.text("New entry", "စာရင်းထည့်"), systemImage: "plus")
                                .font(store.journalFont(.subheadline, weight: .bold))
                        }
                    }
                    .padding(.horizontal, 12).frame(minHeight: 46)
                    .background(PeekTheme.sage, in: RoundedRectangle(cornerRadius: 16))
                }
                .foregroundStyle(PeekTheme.forest)
                .accessibilityLabel(store.text("New entry", "စာရင်းထည့်"))
                .accessibilityShowsLargeContentViewer { Label(store.text("New entry", "စာရင်းထည့်"), systemImage: "plus") }
                .accessibilityIdentifier("new-entry")
            }
            .buttonStyle(.plain).padding(.horizontal, 16).padding(.vertical, 7)
            if wide { Divider() }
        }
        .background(PeekTheme.ground)
    }

    private func tab(_ index: Int, title: String, image: String, wide: Bool) -> some View {
        Button { settingsOpen = false; store.selectedTab = index } label: {
            let horizontal = wide || typeSize.isAccessibilitySize
            let layout = horizontal ? AnyLayout(HStackLayout(spacing: 5)) : AnyLayout(VStackLayout(spacing: 3))
            layout {
                Image(image).resizable().scaledToFit().frame(width: 21, height: 21)
                if !typeSize.isAccessibilitySize {
                    Text(title).font(store.journalFont(wide ? .subheadline : .caption, weight: .semibold))
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: wide ? 130 : .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .foregroundStyle(index == store.selectedTab ? PeekTheme.accent : PeekTheme.muted)
        .accessibilityLabel(title)
        .accessibilityShowsLargeContentViewer { Label(title, image: image) }
        .accessibilityAddTraits(index == store.selectedTab ? .isSelected : [])
        .accessibilityIdentifier(index == 0 ? "tab-transactions" : "tab-budgets")
    }

    @ViewBuilder private var notices: some View {
        if store.notice != nil || store.requiresSignIn || store.canUndo {
            VStack(alignment: .leading, spacing: 8) {
                if let notice = store.notice {
                    HStack {
                        Text(notice).font(.subheadline)
                        Spacer()
                        Button { store.notice = nil } label: {
                            Image(systemName: "xmark").frame(minWidth: 44, minHeight: 44)
                        }.accessibilityLabel(store.text("Dismiss notice", "ပိတ်မည်"))
                    }
                }
                if store.requiresSignIn {
                    Button(store.text("Session expired. Sign in to sync.", "ပြန်ဝင်ပြီး ငွေစာရင်းကို ချိတ်ဆက်ပါ")) { reauthenticate = true }
                }
                if store.canUndo {
                    HStack {
                        Text(store.text("Entry deleted", "ဖျက်ပြီးပါပြီ")); Spacer()
                        Button(store.text("Undo", "ပြန်ယူမည်")) { Task { await store.undo() } }
                    }
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 8)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .padding(.horizontal, 16)
        }
    }

}

private struct AddEntryFlow: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var method: Method?
    @State private var choicesHeight: CGFloat = 340

    private enum Method { case typed, income, voice, scan }

    var body: some View {
        NavigationStack {
            switch method {
            case nil: choices
            case .typed: TransactionEditor(isModal: true)
            case .income: TransactionEditor(initialType: .income, isModal: true)
            case .voice: VoiceView(isModal: true)
            case .scan: ScanView()
            }
        }
        .presentationDetents(method == nil && typeSize < .xxLarge ? [.height(choicesHeight), .large] : [.large])
        .presentationDragIndicator(method == nil ? .visible : .automatic)
        .presentationBackground(PeekTheme.surface)
    }

    private var choices: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center) {
                    Text(store.text("Add an entry", "စာရင်းထည့်မည်"))
                        .font(store.journalFont(.largeTitle))
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.subheadline.weight(.semibold))
                            .frame(width: 44, height: 44)
                            .background(PeekTheme.surface, in: Circle())
                    }
                    .foregroundStyle(PeekTheme.ink)
                    .accessibilityLabel(store.text("Cancel", "မလုပ်တော့ပါ"))
                }
                Button { method = .scan } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 7) {
                            Image("PocketReceipt").resizable().scaledToFit().frame(width: 24, height: 24)
                            Text(store.text("Scan a receipt", "ပြေစာဖတ်မည်"))
                                .font(store.journalFont(.title2, weight: .bold))
                            Text(store.text("Receipt or KPay screenshot", "ပြေစာ သို့မဟုတ် KPay ပုံ"))
                                .font(store.journalFont(.subheadline))
                        }
                        Spacer()
                        if !typeSize.isAccessibilitySize {
                            Image("ReceiptIllustration").resizable().scaledToFit().frame(width: 80, height: 100)
                                .accessibilityHidden(true)
                        }
                    }
                    .foregroundStyle(PeekTheme.forest).padding(18)
                    .frame(maxWidth: .infinity, minHeight: 133, alignment: .leading)
                    .background(PeekTheme.sage, in: RoundedRectangle(cornerRadius: 19))
                }.accessibilityIdentifier("add-scan")
                Button { method = .voice } label: {
                    HStack(spacing: 14) {
                        Image("PocketMicrophone").resizable().scaledToFit().frame(width: 24, height: 24)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(store.text("Say it", "အသံဖြင့်ထည့်မည်")).font(store.journalFont(.headline, weight: .bold))
                            Text(store.text("Speak in Burmese", "မြန်မာလိုပြောမည်")).font(store.journalFont(.subheadline))
                        }
                        Spacer()
                        Image(systemName: "chevron.right").accessibilityHidden(true)
                    }.padding(16).frame(maxWidth: .infinity, minHeight: 75)
                    .foregroundStyle(PeekTheme.ink).background(PeekTheme.raised, in: RoundedRectangle(cornerRadius: 18))
                }.accessibilityIdentifier("add-voice")
                let layout = typeSize >= .xxLarge ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    choice(.typed, store.text("Type it", "ရိုက်ထည့်မည်"), "keyboard")
                    choice(.income, store.text("Add income", "ဝင်ငွေထည့်မည်"), "arrow.down.left")
                }
            }
            .buttonStyle(.plain)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 22)
            .padding(.top, 26)
            .padding(.bottom, 18)
            .onGeometryChange(for: CGFloat.self) { proxy in proxy.size.height } action: { height in
                choicesHeight = ceil(height)
            }
            .frame(maxWidth: 590)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .toolbar(.hidden, for: .navigationBar)
    }

    private func choice(_ method: Method, _ title: String, _ symbol: String) -> some View {
        Button { self.method = method } label: {
            Label(title, systemImage: symbol).font(store.journalFont(.subheadline, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 48).foregroundStyle(PeekTheme.accent)
                .background(PeekTheme.surface, in: RoundedRectangle(cornerRadius: 15))
                .overlay { RoundedRectangle(cornerRadius: 15).strokeBorder(PeekTheme.line) }
        }
    }
}

private struct PocketLoadingView: View {
    var body: some View {
        VStack(spacing: 20) {
            BrandMark(size: 68)
            Text("Pocket Peek").font(.title.bold())
            ProgressView().tint(PeekTheme.accent).accessibilityLabel("Pocket Peek")
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(PeekTheme.ground)
    }
}
