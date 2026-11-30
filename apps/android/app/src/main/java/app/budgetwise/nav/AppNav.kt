package app.budgetwise.nav

import android.net.Uri
import androidx.annotation.StringRes
import androidx.compose.animation.fadeIn
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.compose.dropUnlessResumed
import androidx.navigation.NavController
import androidx.navigation.NavDestination
import androidx.navigation.NavDestination.Companion.hierarchy
import androidx.navigation.NavHostController
import androidx.navigation.NavType
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import androidx.navigation.navArgument
import app.budgetwise.R
import app.budgetwise.data.auth.SessionState
import app.budgetwise.reminders.MonthEndLink
import app.budgetwise.ui.budgets.BudgetsRoute
import app.budgetwise.ui.budgets.BudgetTransactionsRoute
import app.budgetwise.ui.budgets.BudgetTransactionsViewModel
import app.budgetwise.ui.budgets.MonthEndRoute
import app.budgetwise.ui.budgets.PlanEditorRoute
import app.budgetwise.ui.budgets.PlanEditorViewModel
import app.budgetwise.ui.budgets.rememberAskReminders
import app.budgetwise.ui.common.BudgetMotion

import app.budgetwise.ui.common.Lucide
import app.budgetwise.ui.common.SyncChip
import app.budgetwise.ui.common.sessionNoticeFor
import app.budgetwise.ui.common.syncChipFor
import app.budgetwise.ui.login.LoginRoute
import app.budgetwise.ui.manual.AddManualRoute
import app.budgetwise.ui.manual.AddManualViewModel
import app.budgetwise.ui.manual.AddSheetRoute
import app.budgetwise.ui.onboarding.CreateAccountRoute
import app.budgetwise.ui.onboarding.FirstIncomeRoute
import app.budgetwise.ui.onboarding.LanguageRoute
import app.budgetwise.ui.onboarding.SetupVoiceRoute
import app.budgetwise.ui.onboarding.WelcomeScreen
import app.budgetwise.ui.receipt.ReceiptRoute
import app.budgetwise.ui.receipt.ReceiptViewModel
import app.budgetwise.ui.scan.ScanEvent
import app.budgetwise.ui.scan.ScanRoute
import app.budgetwise.ui.settings.SettingsRoute
import app.budgetwise.ui.theme.BudgetWiseTheme
import app.budgetwise.ui.theme.medium
import app.budgetwise.ui.theme.semibold
import app.budgetwise.ui.transactions.ScanAdded
import app.budgetwise.ui.transactions.TransactionsRoute
import app.budgetwise.ui.transactions.TransactionsViewModel
import app.budgetwise.ui.voice.VoiceRoute
import java.time.Instant
import java.time.YearMonth

object Routes {
    const val LANGUAGE = "language"
    const val WELCOME = "welcome"
    const val CREATE_ACCOUNT = "create_account"
    const val LOGIN = "login"
    const val FIRST_INCOME = "first_income"
    const val SETUP_VOICE = "setup_voice"
    const val TRANSACTIONS = "transactions"
    const val MANUAL = "manual"

    /** The add form, starting as income (the Add sheet's Add income). */
    const val MANUAL_INCOME = "manual_income"

    /** The add form changing a saved entry; open it with [editEntry]. */
    const val EDIT_ENTRY = "edit/{${AddManualViewModel.ARG_CLIENT_ID}}"
    const val VOICE = "voice"
    const val SCAN = "scan"
    const val RECEIPT = "receipt/{${ReceiptViewModel.RECEIPT_ID}}"
    const val BUDGETS = "budgets"
    const val BUDGET_TRANSACTIONS = "budget_entries/{${BudgetTransactionsViewModel.ARG_MONTH}}?${BudgetTransactionsViewModel.ARG_CATEGORY}={${BudgetTransactionsViewModel.ARG_CATEGORY}}"
    const val SETTINGS = "settings"

    /** The plan editor for one month (both steps); open it with [budgetPlan]. */
    const val BUDGET_PLAN =
        "budget_plan/{${PlanEditorViewModel.ARG_MONTH}}?${PlanEditorViewModel.ARG_TICK_CARRY}={${PlanEditorViewModel.ARG_TICK_CARRY}}" +
            "&${PlanEditorViewModel.ARG_START_SPLIT}={${PlanEditorViewModel.ARG_START_SPLIT}}" +
            "&${PlanEditorViewModel.ARG_SELECTED_CATEGORY}={${PlanEditorViewModel.ARG_SELECTED_CATEGORY}}"

    /** The end check of a month that is over; open it with [monthEnd]. */
    const val MONTH_END = "month_end/{${PlanEditorViewModel.ARG_MONTH}}"

    /** [RECEIPT] for one scanned receipt, opened from its line in the list. */
    fun receipt(receiptId: String) = "receipt/$receiptId"

    /** [BUDGET_PLAN] for [month] ("budget_plan/2026-11"); [tickCarry] straight after the end check. */
    fun budgetPlan(month: YearMonth, tickCarry: Boolean = false, startSplit: Boolean = false, selectedCategory: String? = null): String {
        val query = buildList {
            if (tickCarry) add("${PlanEditorViewModel.ARG_TICK_CARRY}=true")
            if (startSplit) add("${PlanEditorViewModel.ARG_START_SPLIT}=true")
            if (selectedCategory != null) add("${PlanEditorViewModel.ARG_SELECTED_CATEGORY}=${Uri.encode(selectedCategory)}")
        }
        return "budget_plan/$month" + if (query.isEmpty()) "" else query.joinToString(prefix = "?", separator = "&")
    }

    /** [MONTH_END] for [month]: "month_end/2026-10". */
    fun monthEnd(month: YearMonth): String = "month_end/$month"

    /** The route that opens the entry [clientId] in the form, to change or delete it. */
    fun editEntry(clientId: String): String = "edit/${Uri.encode(clientId)}"

    /** Entries contributing to one category (empty means Everything else) of this month's plan. */
    fun budgetTransactions(month: YearMonth, category: String): String =
        "budget_entries/$month?${BudgetTransactionsViewModel.ARG_CATEGORY}=${Uri.encode(category)}"
}

/**
 * Expired stays in the app (local data visible, the header's sync status asks to sign in); only signed out starts at
 * the welcome screen, which offers create account and sign in, or at the language screen before it while the user
 * has not chosen a language yet ([askLanguage]).
 */
fun startDestinationFor(session: SessionState, askLanguage: Boolean = false): String = when (session) {
    is SessionState.SignedIn, is SessionState.SignedInOffline, SessionState.Expired -> Routes.TRANSACTIONS
    SessionState.SignedOut -> if (askLanguage) Routes.LANGUAGE else Routes.WELCOME
}

/** The screens a signed-out user moves between; signing out leaves them where they are. */
private val SignedOutRoutes = setOf(Routes.LANGUAGE, Routes.WELCOME, Routes.CREATE_ACCOUNT, Routes.LOGIN)

private data class TopLevel(val route: String, @StringRes val label: Int, val icon: ImageVector)

private val TopLevels = listOf(
    TopLevel(Routes.TRANSACTIONS, R.string.nav_transactions, Lucide.Transactions),
    TopLevel(Routes.BUDGETS, R.string.nav_budgets, Lucide.Pie),
)

/** The add form's routes: a new entry, a new income, and a saved entry being changed. */
private val FormRoutes = setOf(Routes.MANUAL, Routes.MANUAL_INCOME, Routes.EDIT_ENTRY)

/**
 * Closes the add form, whichever way it was opened. Not `dropUnlessResumed`: the Saved event is one-shot and already
 * consumed, so dropping it while the entry is not resumed (app in the background, a transition running) would leave
 * the form spinning with saving = true. Checking the current destination still makes a second call (double tap on
 * close) a no-op.
 */
internal fun NavController.closeManual() {
    if (currentDestination?.route in FormRoutes) popBackStack()
}

/**
 * Closes voice after its entries are saved, and the add form under it when voice was opened from there: the entries
 * are in, so the user lands where they started. Like [closeManual], safe to call twice.
 */
internal fun NavController.closeVoiceSaved() {
    if (currentDestination?.route != Routes.VOICE) return
    val fromManual = previousBackStackEntry?.destination?.route == Routes.MANUAL
    popBackStack(if (fromManual) Routes.MANUAL else Routes.VOICE, inclusive = true)
}

/** Where a scan hands its saved entries to Transactions, for the "Added" notice and its Undo. */
private const val SCAN_ADDED_IDS = "scan_added_ids"
private const val SCAN_ADDED_FROM = "scan_added_from"

/**
 * Closes scanning after a save, back to Transactions with the "Added" notice: past the add form too when the scan
 * was opened from it. A second call (the screen is already gone) does nothing.
 */
internal fun NavController.closeScanSaved(saved: ScanEvent.Saved) {
    if (currentDestination?.route != Routes.SCAN) return
    // Nothing new (every KPay row was already saved): no "Added" notice, and no Undo to delete the earlier entries.
    val handle = if (saved.clientIds.isEmpty()) null else runCatching { getBackStackEntry(Routes.TRANSACTIONS) }.getOrNull()?.savedStateHandle
    handle?.let {
        it[SCAN_ADDED_FROM] = saved.merchant
        it[SCAN_ADDED_IDS] = ArrayList(saved.clientIds)
    }
    val fromManual = previousBackStackEntry?.destination?.route == Routes.MANUAL
    popBackStack(if (fromManual) Routes.MANUAL else Routes.SCAN, inclusive = true)
}

/**
 * After a save, go back to the screen that opened the editor. A month-end check returns to Budgets.
 */
internal fun NavController.closePlanEditor() {
    if (currentDestination?.route != Routes.BUDGET_PLAN) return
    if (previousBackStackEntry?.destination?.route in listOf(Routes.TRANSACTIONS, Routes.BUDGET_TRANSACTIONS)) {
        popBackStack()
        return
    }
    if (!popBackStack(Routes.BUDGETS, inclusive = false)) {
        navigate(Routes.BUDGETS) {
            popUpTo(Routes.TRANSACTIONS)
            launchSingleTop = true
        }
    }
}

/**
 * Where a month-end notification leads ([MonthEndLink]): its end check when [session] is the account it was posted
 * for, else Budgets (another account, or an expired session, which cannot save a check). Signed out, nowhere: the
 * welcome screen stays.
 */
internal fun monthEndRouteFor(link: MonthEndLink, session: SessionState): String? = when (session) {
    is SessionState.SignedIn -> if (session.user.id == link.account) Routes.monthEnd(link.month) else Routes.BUDGETS
    is SessionState.SignedInOffline -> if (session.user.id == link.account) Routes.monthEnd(link.month) else Routes.BUDGETS
    SessionState.Expired -> Routes.BUDGETS
    SessionState.SignedOut -> null
}

/**
 * Opens [route] from a notification over Budgets, the way saving a plan lands there, so back from the end check (and
 * the plan editor it goes on to) ends on the Budgets tab.
 */
internal fun NavController.openFromReminder(route: String) {
    navigate(Routes.BUDGETS) {
        popUpTo(Routes.TRANSACTIONS)
        launchSingleTop = true
    }
    if (route != Routes.BUDGETS) navigate(route) { launchSingleTop = true }
}

/** After the end check of a month: the plan editor for [next] in the check's place, with the carry ticked. */
internal fun NavController.openPlanAfterCheck(next: YearMonth) {
    val check = currentBackStackEntry?.takeIf { it.destination.route == Routes.MONTH_END } ?: return
    navigate(Routes.budgetPlan(next, tickCarry = true)) {
        popUpTo(check.destination.id) { inclusive = true }
        launchSingleTop = true
    }
}

/**
 * Closes a receipt deleted on its own screen, back to Transactions ([list]), which deletes its [clientIds] with the
 * "Receipt deleted" notice and Undo, as after a swipe. False, with nothing done, when there is no list under the
 * receipt: its screen then deletes them at once. A second call (the screen is already gone) does nothing.
 */
internal fun NavController.closeReceiptDeleted(list: TransactionsViewModel?, receiptId: String, clientIds: List<String>): Boolean {
    if (currentDestination?.route != Routes.RECEIPT) return true
    if (list == null) return false
    // Hidden before the list draws again, so the receipt's line never shows on the way back.
    list.deleteEntries(receiptId, clientIds)
    popBackStack()
    return true
}

/**
 * Closes the form after Delete entry, back to Transactions ([list]), which deletes the entry [clientId] with the
 * "Entry deleted" notice and Undo, as after a swipe. False, with nothing done, when there is no list under the form:
 * the form then deletes it at once. A second call (the form is already gone) does nothing.
 */
internal fun NavController.closeEntryDeleted(list: TransactionsViewModel?, clientId: String): Boolean {
    if (currentDestination?.route != Routes.EDIT_ENTRY) return true
    if (list == null) return false
    // Hidden before the list draws again, so the entry never shows on the way back. Its line is keyed by its clientId.
    list.deleteEntries(clientId, listOf(clientId))
    popBackStack()
    return true
}

private fun NavDestination?.isOn(route: String) = this?.hierarchy?.any { it.route == route } == true

/**
 * The app shell: a bottom bar with the two tabs and the Add pill on the right, which opens the Add sheet (scan, say,
 * type, or add income); Settings opens from the gear in each tab's header as a pushed screen. Sign-in, Settings and
 * the add form are full screen. Transactions is the root of the signed-in back stack, so the bottom bar pops back to it.
 *
 * [monthEndLink] is a month-end notification the activity was opened with (cold) or handed later (onNewIntent): it is
 * followed once the graph is set ([monthEndRouteFor]), then [onMonthEndLinkHandled] clears it.
 */
@Composable
fun AppNav(
    session: SessionState,
    modifier: Modifier = Modifier,
    askLanguage: Boolean = false,
    navController: NavHostController = rememberNavController(),
    monthEndLink: MonthEndLink? = null,
    onMonthEndLinkHandled: () -> Unit = {},
) {
    val start = remember { startDestinationFor(session, askLanguage) }
    val backStack by navController.currentBackStackEntryAsState()
    val destination = backStack?.destination
    val showBottomBar = TopLevels.any { destination.isOn(it.route) }
    val notice = remember(session) { sessionNoticeFor(session, Instant.now()) }
    val shell: ShellViewModel = hiltViewModel()
    val signals by shell.signals.collectAsStateWithLifecycle()
    val chip = syncChipFor(session, signals.online, signals.status, signals.queued, signals.unsynced)

    // The bottom bar saves each tab's back stack (its ViewModels and scroll position) to restore it later. That state
    // shows one user's data, so it is dropped whenever the user changes. [tabsOwner] is the last signed-in user: it is
    // kept through an expired session, and null after sign-out or when the app started expired (owner unknown).
    var tabsOwner by rememberSaveable { mutableStateOf<String?>(null) }
    fun forgetSavedTabs() = TopLevels.forEach { navController.clearBackStack(it.route) }

    // The NavHost sets the graph while it composes, which can come after this effect first runs (first composition).
    // Until the first back stack entry exists there is no graph to read and nothing saved to clear, so the effect waits
    // and runs again once it does.
    val graphReady = backStack != null
    LaunchedEffect(session, graphReady) {
        if (!graphReady) return@LaunchedEffect
        when (session) {
            // Signing out (Settings) ends at sign-in with nothing behind it, whichever screen the user was on.
            SessionState.SignedOut -> {
                if (navController.currentDestination?.route !in SignedOutRoutes) {
                    navController.navigate(Routes.LOGIN) {
                        popUpTo(navController.graph.id) { inclusive = true }
                        launchSingleTop = true
                    }
                }
                forgetSavedTabs()
                tabsOwner = null
            }
            // Also an account switch straight from an expired session, which never passes through SignedOut.
            is SessionState.SignedIn -> if (session.user.id != tabsOwner) {
                forgetSavedTabs()
                tabsOwner = session.user.id
            }
            is SessionState.SignedInOffline -> if (session.user.id != tabsOwner) {
                forgetSavedTabs()
                tabsOwner = session.user.id
            }
            SessionState.Expired -> Unit
        }
    }

    // After the session effect above, so a link never lands in tabs that are about to be cleared.
    val currentSession by rememberUpdatedState(session)
    val linkHandled by rememberUpdatedState(onMonthEndLinkHandled)
    LaunchedEffect(monthEndLink, graphReady) {
        val link = monthEndLink ?: return@LaunchedEffect
        if (!graphReady) return@LaunchedEffect
        monthEndRouteFor(link, currentSession)?.let(navController::openFromReminder)
        linkHandled()
    }

    // After a plan is saved, the first time: why BudgetWise would like to post the month-end reminder.
    val askReminders = rememberAskReminders()

    fun openSignIn() = navController.navigate(Routes.LOGIN) { launchSingleTop = true }
    fun openSettings() = navController.navigate(Routes.SETTINGS) { launchSingleTop = true }
    fun openLanguage() = navController.navigate(Routes.LANGUAGE) { launchSingleTop = true }
    fun openVoice() = navController.navigate(Routes.VOICE) { launchSingleTop = true }
    fun openScan() = navController.navigate(Routes.SCAN) { launchSingleTop = true }
    fun openForm(route: String) = navController.navigate(route) { launchSingleTop = true }

    // The Add sheet belongs to the tabs: leaving them (signing out under it) closes it. Before the graph is set there
    // is no destination yet, which says nothing: a sheet open before a rotation stays open.
    var adding by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(showBottomBar) { if (!showBottomBar && destination != null) adding = false }

    // Sign in opens sign-in; every other chip opens Settings, which says more about sync.
    fun onChip(chip: SyncChip) = if (chip == SyncChip.SIGN_IN) openSignIn() else openSettings()

    Scaffold(
        modifier = modifier,
        containerColor = BudgetWiseTheme.colors.ground,
        // Each screen handles its own system bar insets; this Scaffold only makes room for the bottom bar.
        contentWindowInsets = WindowInsets(0),
        bottomBar = {
            if (showBottomBar) {
                BottomBar(
                    destination = destination,
                    onTab = { route ->
                        navController.navigate(route) {
                            popUpTo(Routes.TRANSACTIONS) { saveState = true }
                            launchSingleTop = true
                            restoreState = true
                        }
                    },
                    onAdd = { adding = true },
                )
            }
        },
    ) { padding ->
        NavHost(
            navController = navController,
            startDestination = start,
            modifier = Modifier.fillMaxSize().padding(padding).consumeWindowInsets(padding),
            enterTransition = { fadeIn(BudgetMotion.change()) },
            exitTransition = { fadeOut(BudgetMotion.effects()) },
        ) {
            fun enterApp() = navController.navigate(Routes.TRANSACTIONS) {
                popUpTo(navController.graph.id) { inclusive = true }
                launchSingleTop = true
            }
            // Sign in and create account link to each other; going back and forth pops instead of stacking up.
            fun swapTo(route: String) {
                if (navController.previousBackStackEntry?.destination?.route == route) {
                    navController.popBackStack()
                } else {
                    navController.navigate(route) { launchSingleTop = true }
                }
            }
            // First launch opens here with nothing behind it and goes on to welcome; from welcome's chip or Settings
            // it is pushed, and Done goes back.
            composable(Routes.LANGUAGE) {
                val pushed = remember { navController.previousBackStackEntry != null }
                val back = dropUnlessResumed { navController.popBackStack() }
                LanguageRoute(
                    onDone = if (pushed) {
                        back
                    } else {
                        dropUnlessResumed {
                            navController.navigate(Routes.WELCOME) {
                                popUpTo(Routes.LANGUAGE) { inclusive = true }
                                launchSingleTop = true
                            }
                        }
                    },
                    onBack = if (pushed) back else null,
                )
            }
            composable(Routes.WELCOME) {
                WelcomeScreen(
                    onGetStarted = dropUnlessResumed { navController.navigate(Routes.CREATE_ACCOUNT) { launchSingleTop = true } },
                    onSignIn = dropUnlessResumed { navController.navigate(Routes.LOGIN) { launchSingleTop = true } },
                    onLanguage = dropUnlessResumed { openLanguage() },
                )
            }
            // With the voice step onboarding is three steps; without it (no memory for voice, or voice already here) two.
            val steps = if (shell.voiceStep) 3 else 2
            composable(Routes.CREATE_ACCOUNT) {
                CreateAccountRoute(
                    steps = steps,
                    // The new account goes on to this month's income, with onboarding off the back stack.
                    onCreated = {
                        navController.navigate(Routes.FIRST_INCOME) {
                            popUpTo(navController.graph.id) { inclusive = true }
                            launchSingleTop = true
                        }
                    },
                    onSignIn = dropUnlessResumed { swapTo(Routes.LOGIN) },
                    onBack = dropUnlessResumed { navController.popBackStack() },
                )
            }
            composable(Routes.LOGIN) {
                val canGoBack = remember { navController.previousBackStackEntry != null }
                val close = dropUnlessResumed { navController.popBackStack() }
                LoginRoute(
                    onSignedIn = ::enterApp,
                    onClose = if (canGoBack) close else null,
                    onCreateAccount = dropUnlessResumed { swapTo(Routes.CREATE_ACCOUNT) },
                )
            }
            // Onboarding goes on to voice with nothing behind it; voice's step goes on to the app.
            composable(Routes.FIRST_INCOME) {
                FirstIncomeRoute(
                    steps = steps,
                    onDone = {
                        navController.navigate(Routes.SETUP_VOICE) {
                            popUpTo(navController.graph.id) { inclusive = true }
                            launchSingleTop = true
                        }
                    },
                )
            }
            composable(Routes.SETUP_VOICE) {
                SetupVoiceRoute(onDone = ::enterApp)
            }
            composable(Routes.TRANSACTIONS) { entry ->
                val handle = entry.savedStateHandle
                val addedIds by handle.getStateFlow<ArrayList<String>?>(SCAN_ADDED_IDS, null).collectAsStateWithLifecycle()
                TransactionsRoute(
                    chip = chip,
                    sessionNotice = notice,
                    onChip = { chip?.let(::onChip) },
                    onSettings = ::openSettings,
                    onSignIn = ::openSignIn,
                    onAddManual = { navController.navigate(Routes.MANUAL) { launchSingleTop = true } },
                    onOpenCarry = { month ->
                        if (navController.currentDestination?.route == Routes.TRANSACTIONS) {
                            navController.navigate(Routes.budgetPlan(month)) { launchSingleTop = true }
                        }
                    },
                    onOpenVoice = ::openVoice,
                    onOpenScan = ::openScan,
                    onOpenEntry = { navController.navigate(Routes.editEntry(it)) { launchSingleTop = true } },
                    onOpenReceipt = { navController.navigate(Routes.receipt(it)) { launchSingleTop = true } },
                    scanAdded = addedIds?.let { ScanAdded(it, handle.get<String>(SCAN_ADDED_FROM)) },
                    onScanAddedShown = {
                        handle.remove<ArrayList<String>>(SCAN_ADDED_IDS)
                        handle.remove<String>(SCAN_ADDED_FROM)
                    },
                )
            }
            composable(Routes.MANUAL) {
                AddManualRoute(onDone = navController::closeManual)
            }
            composable(
                Routes.MANUAL_INCOME,
                arguments = listOf(navArgument(AddManualViewModel.ARG_INCOME) { type = NavType.BoolType; defaultValue = true }),
            ) {
                AddManualRoute(onDone = navController::closeManual)
            }
            composable(
                Routes.EDIT_ENTRY,
                arguments = listOf(navArgument(AddManualViewModel.ARG_CLIENT_ID) { type = NavType.StringType }),
            ) { entry ->
                // A budget drill-down owns its Undo rather than the Home screen underneath it.
                val budgetEntry = remember(entry) { navController.previousBackStackEntry?.takeIf { it.destination.route == Routes.BUDGET_TRANSACTIONS } }
                val budgetList: BudgetTransactionsViewModel? = budgetEntry?.let { hiltViewModel(it) }
                // The list an entry is opened from, whose ViewModel deletes it with Undo.
                val listEntry = remember(entry) { runCatching { navController.getBackStackEntry(Routes.TRANSACTIONS) }.getOrNull() }
                val list: TransactionsViewModel? = listEntry?.let { hiltViewModel(it) }
                AddManualRoute(
                    onDone = navController::closeManual,
                    onDelete = { id ->
                        if (budgetList != null) {
                            if (navController.currentDestination?.route == Routes.EDIT_ENTRY) {
                                budgetList.deleteFromEditor(id)
                                navController.popBackStack()
                            }
                            true
                        } else navController.closeEntryDeleted(list, id)
                    },
                )
            }
            composable(Routes.SCAN) {
                ScanRoute(
                    onClose = dropUnlessResumed { navController.popBackStack() },
                    // Back to the add form when scanning came from it, else the form in scanning's place.
                    onEnterYourself = dropUnlessResumed {
                        if (navController.previousBackStackEntry?.destination?.route == Routes.MANUAL) {
                            navController.popBackStack()
                        } else {
                            navController.navigate(Routes.MANUAL) {
                                popUpTo(Routes.SCAN) { inclusive = true }
                                launchSingleTop = true
                            }
                        }
                    },
                    onSignIn = ::openSignIn,
                    onSaved = navController::closeScanSaved,
                )
            }
            composable(Routes.RECEIPT) { entry ->
                // The list a receipt is opened from, whose ViewModel deletes it with Undo.
                val listEntry = remember(entry) { runCatching { navController.getBackStackEntry(Routes.TRANSACTIONS) }.getOrNull() }
                val list: TransactionsViewModel? = listEntry?.let { hiltViewModel(it) }
                ReceiptRoute(
                    // Back, or once the receipt has no entries left; a second call (the screen already gone) does nothing.
                    onClose = { if (navController.currentDestination?.route == Routes.RECEIPT) navController.popBackStack() },
                    onDelete = { receiptId, clientIds -> navController.closeReceiptDeleted(list, receiptId, clientIds) },
                )
            }
            composable(Routes.VOICE) {
                VoiceRoute(
                    onClose = dropUnlessResumed { navController.popBackStack() },
                    // Back to the add form when voice came from it, else the form in voice's place.
                    onTypeInstead = dropUnlessResumed {
                        if (navController.previousBackStackEntry?.destination?.route == Routes.MANUAL) {
                            navController.popBackStack()
                        } else {
                            navController.navigate(Routes.MANUAL) {
                                popUpTo(Routes.VOICE) { inclusive = true }
                                launchSingleTop = true
                            }
                        }
                    },
                    onSaved = navController::closeVoiceSaved,
                )
            }
            composable(Routes.BUDGETS) {
                BudgetsRoute(
                    chip = chip,
                    onChip = { chip?.let(::onChip) },
                    onSettings = ::openSettings,
                    onEditPlan = { month ->
                        if (navController.currentDestination?.route == Routes.BUDGETS) {
                            navController.navigate(Routes.budgetPlan(month)) { launchSingleTop = true }
                        }
                    },
                    onOpenCategory = { month, category ->
                        if (navController.currentDestination?.route == Routes.BUDGETS) {
                            navController.navigate(Routes.budgetTransactions(month, category)) { launchSingleTop = true }
                        }
                    },
                    onCheckMonth = { month ->
                        if (navController.currentDestination?.route == Routes.BUDGETS) {
                            navController.navigate(Routes.monthEnd(month)) { launchSingleTop = true }
                        }
                    },
                )
            }
            composable(
                Routes.BUDGET_TRANSACTIONS,
                arguments = listOf(
                    navArgument(BudgetTransactionsViewModel.ARG_MONTH) { type = NavType.StringType },
                    navArgument(BudgetTransactionsViewModel.ARG_CATEGORY) { type = NavType.StringType; defaultValue = "" },
                ),
            ) {
                BudgetTransactionsRoute(
                    onBack = dropUnlessResumed { navController.popBackStack() },
                    onOpenEntry = { navController.navigate(Routes.editEntry(it)) { launchSingleTop = true } },
                    onEditBudget = { month, category ->
                        if (navController.currentDestination?.route == Routes.BUDGET_TRANSACTIONS) {
                            navController.navigate(Routes.budgetPlan(month, startSplit = true, selectedCategory = category)) { launchSingleTop = true }
                        }
                    },
                )
            }
            composable(
                Routes.BUDGET_PLAN,
                arguments = listOf(
                    navArgument(PlanEditorViewModel.ARG_MONTH) { type = NavType.StringType },
                    navArgument(PlanEditorViewModel.ARG_TICK_CARRY) { type = NavType.BoolType; defaultValue = false },
                    navArgument(PlanEditorViewModel.ARG_START_SPLIT) { type = NavType.BoolType; defaultValue = false },
                    navArgument(PlanEditorViewModel.ARG_SELECTED_CATEGORY) { type = NavType.StringType; nullable = true; defaultValue = null },
                ),
            ) {
                PlanEditorRoute(
                    onClose = dropUnlessResumed { navController.popBackStack() },
                    onSaved = {
                        navController.closePlanEditor()
                        askReminders()
                    },
                )
            }
            composable(Routes.MONTH_END, arguments = listOf(navArgument(PlanEditorViewModel.ARG_MONTH) { type = NavType.StringType })) {
                MonthEndRoute(
                    onClose = dropUnlessResumed { navController.popBackStack() },
                    onChecked = navController::openPlanAfterCheck,
                )
            }
            composable(Routes.SETTINGS) {
                val back = dropUnlessResumed { navController.popBackStack() }
                SettingsRoute(onSignIn = ::openSignIn, onLanguage = ::openLanguage, onBack = back)
            }
        }
    }

    AddSheetRoute(
        visible = adding && showBottomBar,
        onClose = { adding = false },
        onScan = ::openScan,
        onOpenVoice = ::openVoice,
        onTypeIt = { openForm(Routes.MANUAL) },
        onAddIncome = { openForm(Routes.MANUAL_INCOME) },
    )
}

/**
 * Transactions and Budgets with the anchored Add action on the right, matching the approved Draft 3 shell.
 */
@Composable
private fun BottomBar(destination: NavDestination?, onTab: (String) -> Unit, onAdd: () -> Unit) {
    val colors = BudgetWiseTheme.colors
    Column(Modifier.fillMaxWidth().background(colors.navBackground)) {
        HorizontalDivider(thickness = 1.dp, color = colors.navBorder)
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .windowInsetsPadding(WindowInsets.navigationBars)
                .heightIn(min = 76.dp)
                .padding(start = 20.dp, end = 20.dp, bottom = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Tab(TopLevels[0], destination.isOn(TopLevels[0].route), onTab, Modifier.weight(104f))
            Tab(TopLevels[1], destination.isOn(TopLevels[1].route), onTab, Modifier.weight(64f))
            AddPill(onAdd, Modifier.weight(142f))
        }
    }
}

@Composable
private fun Tab(item: TopLevel, selected: Boolean, onTab: (String) -> Unit, modifier: Modifier = Modifier) {
    val colors = BudgetWiseTheme.colors
    val type = BudgetWiseTheme.type
    val tint = if (selected) colors.accent else colors.muted
    val indicator = animateColorAsState(
        if (selected) colors.accent else androidx.compose.ui.graphics.Color.Transparent,
        BudgetMotion.effects(), label = "tabIndicator",
    )
    // The selected tab is sage, icon and label; no pill behind it.
    Column(
        modifier = modifier
            .heightIn(min = 56.dp)
            .clip(RoundedCornerShape(16.dp))
            .selectable(selected = selected, role = Role.Tab, onClick = { onTab(item.route) }),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(if (type.burmese) 0.dp else 4.dp, Alignment.CenterVertically),
    ) {
        Box(Modifier.fillMaxWidth().height(2.dp).drawBehind { drawRect(indicator.value) })
        Icon(item.icon, contentDescription = null, tint = tint, modifier = Modifier.size(22.dp))
        Text(
            text = stringResource(item.label),
            style = if (selected) type.size12.semibold else type.size12.medium,
            color = tint,
            maxLines = 2,
        )
    }
}

@Composable
private fun AddPill(onAdd: () -> Unit, modifier: Modifier = Modifier) {
    val colors = BudgetWiseTheme.colors
    Row(
        modifier = modifier
            .heightIn(min = 52.dp)
            .clip(RoundedCornerShape(18.dp))
            .background(colors.sageFill)
            .clickable(role = Role.Button, onClick = onAdd)
            .padding(horizontal = 10.dp, vertical = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(Lucide.PlusBold, contentDescription = null, tint = colors.onSageFill, modifier = Modifier.size(20.dp))
        Text(stringResource(R.string.manual_title), style = BudgetWiseTheme.type.size15.semibold, color = colors.onSageFill, maxLines = 2)
    }
}
