#if DEBUG
import SwiftUI
import PocketPeekCore

/// Opens one screen directly at launch, for visual checks without taps. DEBUG builds only.
///
/// Launch arguments (all after the bundle id in `xcrun simctl launch`):
/// - `-demo -design-lab`            demo mode on a separate local ledger; no network, no account. Always pass both.
/// - `-ui-screen <name>`            the screen to show; names are the `DebugGallery.Screen` raw values below.
///                                  Without it the app opens normally on Overview.
/// - `-overview-data <fixture>`     the data set: `demo` (default), `worst`, `empty`, `one`, `thousand`, `stress`
///                                  (`OverviewDataFixture` in `DebugFixtures.swift`, `StressFixture.swift`).
/// - `-language my` / `-language en`   app language (Burmese or English).
/// - `-myanmarDigits YES`           Myanmar digits in money.
/// - `-ui-banners`                  also raises a sample error and notice, to check the banners.
///
/// Text size is a simulator setting, set before launch:
///   `xcrun simctl ui <id> content_size extra-extra-extra-large`
///   `xcrun simctl ui <id> content_size accessibility-extra-extra-extra-large`
///   `xcrun simctl ui <id> content_size large`    (the default; set it back when done)
///
/// Example:
///   `xcrun simctl launch --terminate-running-process <id> app.budgetwise.ios -demo -design-lab -overview-data stress -ui-screen receipt`
///   `xcrun simctl io <id> screenshot /path/shot.png`
///
/// A fixture is written to the simulator once and then kept, edits included. To seed it again after changing
/// fixture code, delete the app first: `xcrun simctl uninstall <id> app.budgetwise.ios`.
///
/// To add a state (a pre-filled draft, an error, a second page): add a case to `Screen`, then build it in
/// `DebugGalleryHost.direct` (a view shown on its own) or `DebugGalleryHost.prepare` (a route or sheet of the
/// real shell). Sample inputs live in `DebugSamples`.
enum DebugGallery {
    enum Screen: String, CaseIterable {
        case welcome
        case createAccount = "create-account"
        case signIn = "sign-in"
        case getStarted = "get-started"
        case firstIncome = "first-income"
        case overview
        /// Overview on last month and on next month (Home worker).
        case overviewPast = "overview-past"
        case overviewFuture = "overview-future"
        case chooseMonth = "choose-month"
        case balance
        case allEntries = "all-entries"
        case receipt
        case editor
        case voice
        case scan
        case review
        // Add entry states (Add entry worker). The part after the first dash is the forced state, read by
        // `AddEntryForced` in `UI/AddEntry/AddEntryDebug.swift`. Forced states never read or write drafts.
        /// Editor drafts: 16-digit amount, cleared amount, 200-unit description, Burmese text, income,
        /// restored-draft notice, receipt items, and editing a saved entry.
        case editorMax = "editor-max"
        case editorEmpty = "editor-empty"
        case editorLong = "editor-long"
        case editorBurmese = "editor-burmese"
        case editorIncome = "editor-income"
        case editorRestored = "editor-restored"
        case editorItems = "editor-items"
        case editorEdit = "editor-edit"
        /// Voice: no models, download in progress, verifying, download failed, microphone denied, ready,
        /// recording, recognising, a recording problem, words before and after consent, interpreting, two
        /// readings, no entry found, and a spending answer.
        case voiceSetup = "voice-setup"
        case voiceDownloading = "voice-downloading"
        case voiceVerifying = "voice-verifying"
        case voiceFailed = "voice-failed"
        case voiceDenied = "voice-denied"
        case voiceReady = "voice-ready"
        case voiceRecording = "voice-recording"
        case voiceTranscribing = "voice-transcribing"
        case voiceProblem = "voice-problem"
        case voiceWords = "voice-words"
        case voiceConsented = "voice-consented"
        case voiceParsing = "voice-parsing"
        case voiceReadings = "voice-readings"
        case voiceOther = "voice-other"
        case voiceAnswer = "voice-answer"
        /// Scan: consent page, camera frame (drawn, no camera), no camera, permission denied, reading,
        /// not a receipt, foreign currency, failure, and a read receipt.
        case scanConsent = "scan-consent"
        case scanCamera = "scan-camera"
        case scanUnavailable = "scan-unavailable"
        case scanDenied = "scan-denied"
        case scanReading = "scan-reading"
        case scanUnknown = "scan-unknown"
        case scanCurrency = "scan-currency"
        case scanFailed = "scan-failed"
        case scanFound = "scan-found"
        /// Review: the fixture's largest receipt (100 items with `-overview-data stress`), one item, no
        /// entries, total not matching, quantity and price limits, a payment, a payment history, voice
        /// entries, the saved state, and editing a saved receipt.
        case review100 = "review-100"
        case reviewOne = "review-one"
        case reviewEmpty = "review-empty"
        case reviewMismatch = "review-mismatch"
        case reviewLimits = "review-limits"
        case reviewPayment = "review-payment"
        case reviewHistory = "review-history"
        case reviewVoice = "review-voice"
        case reviewSaved = "review-saved"
        case reviewReceipt = "review-receipt"
        case budgets
        case category
        case planEditor = "plan-editor"
        case chooseAmount = "choose-amount"
        case addCategory = "add-category"
        case monthEnd = "month-end"
        case settings
        case deleteAccount = "delete-account"
        /// Budgets and Settings states (Budgets worker); `BudgetGallery` in `UI/Budgets` sets them up.
        case budgetsPast = "budgets-past"
        case budgetsChecked = "budgets-checked"
        case budgetsFuture = "budgets-future"
        case budgetsDue = "budgets-due"
        case categoryElse = "category-else"
        case planEditorOver = "plan-editor-over"
        case planEditorError = "plan-editor-error"
        case planEditorZero = "plan-editor-zero"
        case planEditorNew = "plan-editor-new"
        case planEditorCategory = "plan-editor-category"
        case chooseAmountMax = "choose-amount-max"
        case chooseAmountEmpty = "choose-amount-empty"
        case addCategoryPicked = "add-category-picked"
        case monthEndReady = "month-end-ready"
        case monthEndMore = "month-end-more"
        case monthEndLess = "month-end-less"
        case monthEndZero = "month-end-zero"
        case monthEndEmpty = "month-end-empty"
        case monthEndInvalid = "month-end-invalid"
        case monthEndSaving = "month-end-saving"
        case monthEndChecked = "month-end-checked"
        case settingsAccounts = "settings-accounts"
        case settingsDenied = "settings-denied"
        case settingsDownloading = "settings-downloading"
        case settingsVoiceFailed = "settings-voice-failed"
        case settingsSignIn = "settings-signin"
        case deleteAccountEmpty = "delete-account-empty"
        case deleteAccountWrong = "delete-account-wrong"
        case deleteAccountBusy = "delete-account-busy"
    }

    /// The screen named by `-ui-screen`, if any. An unknown name is ignored.
    static let requestedScreen: Screen? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-ui-screen"), index + 1 < arguments.count else { return nil }
        return Screen(rawValue: arguments[index + 1])
    }()
}

/// Sample inputs for gallery screens, taken from the selected fixture where possible.
@MainActor
enum DebugSamples {
    static func month() -> String { Finance.month() }

    static func previousMonth() -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Yangon") ?? .current
        return Finance.month(calendar.date(byAdding: .month, value: -1, to: Date()) ?? Date())
    }

    /// The first receipt in the data, preferring the one with the most items.
    static func receiptID(_ store: AppStore) -> String {
        let receipts = store.transactions.filter { $0.receiptId != nil }
        let best = receipts.max { ($0.items?.count ?? 0) < ($1.items?.count ?? 0) }
        return best?.receiptId ?? "00000000-0000-4000-8000-000000000000"
    }

    /// The first category of this month's plan, or "everything else" when there is no plan.
    static func category(_ store: AppStore) -> BudgetCategory {
        guard let plan = store.monthPlans.first(where: { $0.month == month() }) else { return .everythingElse }
        return store.categoryAllocations(for: plan).first?.category ?? .everythingElse
    }

    /// The categories this month's plan does not use yet.
    static func unusedCategories(_ store: AppStore) -> [String] {
        let used = Set(store.monthPlans.first { $0.month == month() }?.shares.map(\.category) ?? [])
        return store.categories.filter { $0 != "Income" && !used.contains($0) }
    }

    /// A scanned receipt to review: the fixture's largest receipt when it has one, else a small City Mart one.
    static func scanResult(_ store: AppStore) -> ScanResult {
        let id = receiptID(store)
        let saved = store.transactions.filter { $0.receiptId == id }
        if !saved.isEmpty {
            let entries = saved.map { row in
                DraftEntry(type: row.type, amount: row.amount, category: row.category, description: row.description, date: row.date,
                           items: row.items?.map { ScanItem(name: $0.name, amount: $0.amount, quantity: $0.quantity, unitPrice: $0.unitPrice) })
            }
            return ScanResult(kind: "receipt", currency: "MMK", merchant: saved.first?.merchant, date: saved.first?.date,
                              total: saved.reduce(0) { $0 + $1.amount }, entries: entries)
        }
        let today = Finance.date()
        return ScanResult(kind: "receipt", currency: "MMK", merchant: "City Mart", date: today, total: 24_800, entries: [
            DraftEntry(type: .expense, amount: 18_400, category: "Groceries", description: "City Mart", date: today, items: [
                ScanItem(name: "Rice 5 kg", amount: 12_500, quantity: 1, unitPrice: 12_500),
                ScanItem(name: "Cooking oil", amount: 5_900, quantity: 1, unitPrice: 5_900)
            ]),
            DraftEntry(type: .expense, amount: 6_400, category: "Health", description: "City Mart", date: today, dateGuessed: true, items: [
                ScanItem(name: "Paracetamol", amount: 6_400, quantity: 2, unitPrice: 3_200)
            ])
        ])
    }
}

/// Builds the screen `-ui-screen` asked for: either on its own, or as a route or sheet of the real shell.
struct DebugGalleryHost: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var router: AppRouter
    let screen: DebugGallery.Screen
    @State private var prepared = false

    var body: some View {
        Group {
            if store.session == nil {
                // Demo mode always has a session; this guards a launch without `-demo -design-lab`.
                StubScreen(name: "Debug gallery", detail: "Launch with -demo -design-lab")
            } else if let direct {
                direct.ppErrorBanner()
            } else if prepared {
                MainShell(router: router)
            } else {
                LaunchView()
            }
        }
        .task {
            guard !prepared else { return }
            prepare()
            if ProcessInfo.processInfo.arguments.contains("-ui-banners") {
                store.error = "This entry changed or was deleted. Refresh and try again."
                store.notice = store.text("Entries are saved on this iPhone. Sync will retry when available.",
                                          "စာရင်းတွေကို ဒီဖုန်းမှာ သိမ်းထားပါတယ်။ ချိတ်ဆက်နိုင်တဲ့အခါ ပြန်စမ်းပါမယ်။")
            }
            prepared = true
        }
    }

    /// Screens shown on their own, outside the shell.
    private var direct: AnyView? {
        let owner = store.session?.user.id ?? ""
        switch screen {
        case .welcome: return AnyView(AuthFlow(start: .welcome))
        case .createAccount: return AnyView(AuthFlow(start: .createAccount))
        case .signIn: return AnyView(AuthFlow(start: .signIn))
        case .getStarted: return AnyView(OnboardingFlow(start: .getStarted))
        case .firstIncome: return AnyView(OnboardingFlow(start: .firstIncome))
        case .review:
            let result = DebugSamples.scanResult(store)
            return AnyView(sheetHost {
                NavigationStack {
                    ReviewDraftScreen(entries: result.entries, source: .scan, owner: owner, receipt: result)
                }
                .presentationDetents([.large])
            })
        case let state where AddEntryDebug.isReview(state):
            return AnyView(sheetHost { AddEntryDebug.reviewScreen(state, store: store, owner: owner) })
        case .chooseAmount:
            return AnyView(sheetHost {
                ChooseAmountSheet(title: store.categoryTitle("Groceries"), initial: 160_000, suggestion: 150_000) { _ in }
            })
        case .addCategory, .addCategoryPicked:
            return AnyView(sheetHost {
                AddCategorySheet(month: DebugSamples.month(), available: DebugSamples.unusedCategories(store)) { _ in }
            })
        case .chooseAmountMax:
            return AnyView(sheetHost {
                ChooseAmountSheet(title: store.categoryTitle("Groceries"), initial: Finance.maxKyat, suggestion: Finance.maxKyat) { _ in }
            })
        case .chooseAmountEmpty:
            return AnyView(sheetHost {
                ChooseAmountSheet(title: store.categoryTitle("Groceries")) { _ in }
            })
        default: return nil
        }
    }

    /// Screens reached through the real shell: set the router before the shell appears.
    private func prepare() {
        let month = DebugSamples.month()
        switch screen {
        case .overview: router.tab = .home
        case .overviewPast: router.homeMonth = DebugSamples.previousMonth()
        case .overviewFuture: router.homeMonth = HomeMath.month(month, adding: 1)
        case .budgets: router.tab = .budgets
        case .chooseMonth: router.present(.chooseMonth(.home))
        case .balance: router.homePath = [.balanceBreakdown(month: month)]
        case .allEntries: router.homePath = [.allEntries(month: nil)]
        case .receipt: router.homePath = [.receipt(id: DebugSamples.receiptID(store))]
        case .editor: router.addEntry(.manual)
        case .voice: router.addEntry(.voice)
        case .scan: router.addEntry(.scan)
        case let state where AddEntryDebug.mode(state) != nil:
            router.addEntry(AddEntryDebug.mode(state) ?? .manual, type: AddEntryDebug.type(state))
        case .editorEdit, .reviewReceipt:
            if let rows = AddEntryDebug.editingRows(screen, store: store) { router.edit(rows) }
        case .category:
            router.tab = .budgets
            router.budgetsPath = [.categoryEntries(month: month, category: DebugSamples.category(store))]
        case .planEditor:
            router.tab = .budgets
            router.present(.planEditor(month: month, startingCategory: nil))
        case .monthEnd:
            router.tab = .budgets
            router.present(.monthEndCheck(month: DebugSamples.previousMonth()))
        case .settings: router.homePath = [.settings]
        case .deleteAccount: router.homePath = [.settings, .deleteAccount]
        case _ where BudgetGallery.names.contains(screen.rawValue):
            BudgetGallery.prepare(screen.rawValue, store: store, router: router)
        default: break
        }
    }

    /// Presents content as a sheet over an empty Paper screen, the way a screen would present it.
    private func sheetHost<Content: View>(@ViewBuilder _ content: @escaping () -> Content) -> some View {
        PP.Color.paper.ignoresSafeArea()
            .sheet(isPresented: .constant(true)) {
                content()
                    .environmentObject(store)
                    .environmentObject(router)
                    .ppErrorBanner()
                    .presentationBackground(PP.Color.paper)
            }
    }
}

/// Switches the design-lab data set on the device. Settings shows it in design-lab mode only.
struct DesignLabSwitcher: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        PPCard(verticalPadding: 14) {
            MonoLabel("Design lab data")
            ChipFlow {
                ForEach(OverviewDataFixture.allCases, id: \.self) { fixture in
                    Chip(fixture.rawValue, isSelected: store.designData == fixture) {
                        Task { await store.selectDesignData(fixture) }
                    }
                }
            }
            .padding(.top, 6)
            .disabled(store.loadingDesignData)
        }
        .accessibilityIdentifier("design-lab-data")
    }
}
#endif
