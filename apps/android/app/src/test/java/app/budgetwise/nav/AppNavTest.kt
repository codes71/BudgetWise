package app.budgetwise.nav

import android.content.Context
import androidx.annotation.StringRes
import androidx.compose.material3.Text
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.lifecycle.Lifecycle
import androidx.navigation.NavHostController
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.rememberNavController
import androidx.test.core.app.ApplicationProvider
import androidx.work.Configuration
import androidx.work.testing.SynchronousExecutor
import androidx.work.testing.WorkManagerTestInitHelper
import app.budgetwise.HiltTestActivity
import app.budgetwise.LanguageStore
import app.budgetwise.R
import app.budgetwise.VoiceAvailability
import app.budgetwise.di.VoiceAvailabilityModule
import app.budgetwise.testing.FakeVoiceAvailability
import app.budgetwise.data.auth.AuthBindingsModule
import app.budgetwise.data.auth.SessionManager
import app.budgetwise.data.auth.SessionState
import app.budgetwise.data.auth.StoredSession
import app.budgetwise.data.auth.TokenStore
import app.budgetwise.data.auth.UserInfo
import app.budgetwise.reminders.MonthEndLink
import app.budgetwise.testing.FakeMonthPlanSource
import app.budgetwise.testing.FakeNetworkStatus
import app.budgetwise.testing.FakeSettingsStore
import app.budgetwise.testing.FakeSyncControls
import app.budgetwise.testing.FakeTokenStore
import app.budgetwise.testing.FakeTransactionStore
import app.budgetwise.testing.TestUser
import app.budgetwise.ui.budgets.BudgetTransactionsViewModel
import app.budgetwise.ui.budgets.PlanEditorViewModel
import app.budgetwise.ui.transactions.TransactionsViewModel
import app.budgetwise.ui.theme.BudgetWiseTheme
import dagger.hilt.android.testing.BindValue
import dagger.hilt.android.testing.HiltAndroidRule
import dagger.hilt.android.testing.HiltAndroidTest
import dagger.hilt.android.testing.HiltTestApplication
import dagger.hilt.android.testing.UninstallModules
import java.time.Clock
import java.time.Instant
import java.time.YearMonth
import javax.inject.Inject
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** The shell with the real Hilt graph (sign-in uses `hiltViewModel()`); only the Keystore token store is faked. */
@HiltAndroidTest
@UninstallModules(AuthBindingsModule::class, VoiceAvailabilityModule::class)
@RunWith(RobolectricTestRunner::class)
@Config(application = HiltTestApplication::class, qualifiers = "w411dp-h914dp")
class AppNavTest {
    @get:Rule(order = 0) val hilt = HiltAndroidRule(this)
    @get:Rule(order = 1) val compose = createAndroidComposeRule<HiltTestActivity>()

    /** What an expired token leaves behind: no token, the user identity kept (see SessionManager.onUnauthorized). */
    @BindValue @JvmField val tokenStore: TokenStore = FakeTokenStore(StoredSession("", Instant.EPOCH, TestUser))

    /** A phone with the memory for voice, so onboarding has its voice step (Robolectric reports no memory). */
    @BindValue @JvmField val voice: VoiceAvailability = FakeVoiceAvailability(supported = true)

    @Inject lateinit var session: SessionManager

    @Inject lateinit var language: LanguageStore

    @Before
    fun setUp() {
        // Settings reads queued work from WorkManager; HiltTestApplication does not configure it.
        WorkManagerTestInitHelper.initializeTestWorkManager(
            ApplicationProvider.getApplicationContext<Context>(),
            Configuration.Builder().setExecutor(SynchronousExecutor()).build(),
        )
        hilt.inject()
        runBlocking { session.load() }
    }

    private fun text(@StringRes id: Int) = compose.activity.getString(id)

    private fun showApp(state: SessionState? = null) = compose.setContent {
        val live by session.state.collectAsState()
        BudgetWiseTheme { AppNav(session = state ?: live) }
    }

    @Test
    fun anExpiredSessionShowsTheSignInChip() {
        assertEquals(SessionState.Expired, session.state.value)
        showApp()

        // Expired keeps the user in the app: transactions with the bottom bar, and the header's chip asks to sign in.
        compose.onNodeWithText(text(R.string.nav_budgets)).assertIsDisplayed()
        compose.onNode(hasContentDescription(text(R.string.chip_sign_in_description)) and hasClickAction())
            .assertIsDisplayed()
            .performClick()

        // Sign-in opens with the known email filled in, and without the bottom bar.
        compose.onNodeWithText(TestUser.email).assertIsDisplayed()
        compose.onNode(hasText(text(R.string.login_submit), substring = true) and hasClickAction()).assertIsDisplayed()
        compose.onNodeWithText(text(R.string.nav_budgets)).assertDoesNotExist()
    }

    @Test
    fun theGearOpensSettingsOnTopWithABackArrow() {
        showApp()

        compose.onNodeWithContentDescription(text(R.string.nav_settings)).performClick()
        compose.onNodeWithText(text(R.string.settings_title)).assertIsDisplayed()
        compose.onNodeWithText(text(R.string.nav_budgets)).assertDoesNotExist()

        compose.onNodeWithContentDescription(text(R.string.action_back)).performClick()
        compose.onNodeWithText(text(R.string.settings_title)).assertDoesNotExist()
        compose.onNodeWithText(text(R.string.nav_budgets)).assertIsDisplayed()
    }

    private fun openAddSheet() {
        compose.onNode(hasText(text(R.string.manual_title)) and hasClickAction()).performClick()
        compose.onNodeWithText(text(R.string.add_scan_detail)).assertIsDisplayed()
    }

    @Test
    fun theAddPillOpensTheSheetAndTypeItOpensTheForm() {
        showApp()

        openAddSheet()
        // This phone has the memory for voice, so Say it is offered.
        compose.onNodeWithText(text(R.string.add_say_it_example)).assertIsDisplayed()
        compose.onNode(hasText(text(R.string.add_type_it)) and hasClickAction()).performClick()

        compose.onNodeWithText(text(R.string.manual_title)).assertIsDisplayed()
        compose.onNodeWithText(text(R.string.add_scan_detail)).assertDoesNotExist()
        compose.onNodeWithText(text(R.string.nav_budgets)).assertDoesNotExist()
    }

    @Test
    fun addIncomeOpensTheFormAsIncomeAndClosingItLeavesTheSheetClosed() {
        showApp()

        openAddSheet()
        compose.onNode(hasText(text(R.string.add_income)) and hasClickAction()).performClick()
        compose.onNodeWithText(text(R.string.manual_income_note)).assertIsDisplayed()

        compose.onNodeWithContentDescription(text(R.string.action_close)).performClick()
        compose.onNodeWithText(text(R.string.nav_budgets)).assertIsDisplayed()
        compose.onNodeWithText(text(R.string.add_scan_detail)).assertDoesNotExist()
    }

    @Test
    fun theAddPillWorksFromBudgetsToo() {
        showApp()

        compose.onNodeWithText(text(R.string.nav_budgets)).performClick()
        openAddSheet()
        compose.onNode(hasText(text(R.string.scan_entry)) and hasClickAction()).assertIsDisplayed()
    }

    @Test
    fun anEntryThatIsGoneClosesTheEditForm() {
        lateinit var nav: NavHostController
        compose.setContent {
            nav = rememberNavController()
            BudgetWiseTheme { AppNav(session = session.state.collectAsState().value, navController = nav) }
        }

        assertEquals("edit/a%20b", Routes.editEntry("a b"))
        compose.runOnIdle { nav.navigate(Routes.editEntry("gone")) }
        // Room answers on its own thread that there is no such entry, and the form closes.
        compose.waitUntil(5_000) { compose.runOnIdle { nav.currentDestination?.route } == Routes.TRANSACTIONS }
        assertEquals(listOf(Routes.TRANSACTIONS), compose.runOnIdle { nav.currentBackStack.value.mapNotNull { it.destination.route } })
    }

    @Test
    fun signedOutStartsAtTheWelcomeScreenWithoutTheBottomBar() {
        showApp(SessionState.SignedOut)

        compose.onNode(hasText(text(R.string.welcome_get_started)) and hasClickAction()).assertIsDisplayed()
        compose.onNodeWithText(text(R.string.nav_transactions)).assertDoesNotExist()
        // Both ways in: the link opens sign-in, and its back arrow returns to the welcome screen.
        compose.onNode(hasText(text(R.string.login_submit), substring = true) and hasClickAction()).performClick()
        compose.onNodeWithText(text(R.string.login_title)).assertIsDisplayed()
        compose.onNodeWithContentDescription(text(R.string.action_back)).performClick()
        compose.onNode(hasText(text(R.string.welcome_get_started)) and hasClickAction()).assertIsDisplayed()
    }

    @Test
    fun firstLaunchAsksForTheLanguageBeforeWelcome() {
        lateinit var nav: NavHostController
        compose.setContent {
            nav = rememberNavController()
            BudgetWiseTheme { AppNav(session = SessionState.SignedOut, askLanguage = true, navController = nav) }
        }

        // Both languages, each in its own script, and no way back from the first screen.
        compose.onNodeWithText(text(R.string.draft3_language_title)).assertIsDisplayed()
        compose.onNodeWithText(text(R.string.language_burmese)).assertIsDisplayed()
        compose.onNodeWithContentDescription(text(R.string.action_back)).assertDoesNotExist()

        compose.onNode(hasText(text(R.string.language_continue)) and hasClickAction()).performClick()
        compose.onNode(hasText(text(R.string.welcome_get_started)) and hasClickAction()).assertIsDisplayed()
        assertEquals(listOf(Routes.WELCOME), compose.runOnIdle { nav.currentBackStack.value.mapNotNull { it.destination.route } })
        assertTrue("the next start goes straight to welcome", language.chosen)
    }

    @Test
    fun theWelcomeLanguageChipOpensTheLanguageScreenAndDoneComesBack() {
        showApp(SessionState.SignedOut)

        compose.onNodeWithContentDescription("${text(R.string.settings_language)}, ${text(R.string.language_english)}").performClick()
        compose.onNodeWithText(text(R.string.draft3_language_title)).assertIsDisplayed()
        compose.onNode(hasText(text(R.string.language_done)) and hasClickAction()).performClick()
        compose.onNode(hasText(text(R.string.welcome_get_started)) and hasClickAction()).assertIsDisplayed()
    }

    @Test
    fun skippingTheIncomeAndVoiceStepsOpensTheAppWithNothingBehindIt() {
        lateinit var nav: NavHostController
        compose.setContent {
            nav = rememberNavController()
            BudgetWiseTheme { AppNav(session = SessionState.SignedInOffline(TestUser), navController = nav) }
        }
        // Where a new account lands: onboarding is already off the back stack.
        compose.runOnIdle {
            nav.navigate(Routes.FIRST_INCOME) { popUpTo(nav.graph.id) { inclusive = true } }
        }

        compose.onNodeWithText(text(R.string.draft3_income_title)).assertIsDisplayed()
        compose.onNodeWithText(text(R.string.nav_budgets)).assertDoesNotExist()
        compose.onNode(hasText(text(R.string.income_skip)) and hasClickAction()).performClick()

        // The last step offers voice, with no way back to the income step.
        compose.onNodeWithText(text(R.string.draft3_setup_title)).assertIsDisplayed()
        assertEquals(listOf(Routes.SETUP_VOICE), compose.runOnIdle { nav.currentBackStack.value.mapNotNull { it.destination.route } })
        compose.onNode(hasText(text(R.string.voice_not_now)) and hasClickAction()).performClick()

        compose.onNodeWithText(text(R.string.nav_budgets)).assertIsDisplayed()
        assertEquals(listOf(Routes.TRANSACTIONS), compose.runOnIdle { nav.currentBackStack.value.mapNotNull { it.destination.route } })
    }

    @Test
    fun signInAndCreateAccountSwapWithoutStackingUp() {
        lateinit var nav: NavHostController
        compose.setContent {
            nav = rememberNavController()
            BudgetWiseTheme { AppNav(session = SessionState.SignedOut, navController = nav) }
        }

        compose.onNode(hasText(text(R.string.welcome_get_started)) and hasClickAction()).performClick()
        compose.onNode(hasText(text(R.string.login_submit), substring = true) and hasClickAction()).performClick()
        compose.onNode(hasText(text(R.string.login_make_account), substring = true) and hasClickAction()).performClick()
        compose.onNode(hasText(text(R.string.login_submit), substring = true) and hasClickAction()).performClick()
        val stack = compose.runOnIdle { nav.currentBackStack.value.mapNotNull { it.destination.route } }
        assertEquals(listOf(Routes.WELCOME, Routes.CREATE_ACCOUNT, Routes.LOGIN), stack)
    }

    @Test
    fun signedOutInTheFirstCompositionDoesNotTouchTheGraphTooEarly() {
        lateinit var nav: NavHostController
        compose.setContent {
            nav = rememberNavController()
            BudgetWiseTheme { AppNav(session = SessionState.SignedOut, navController = nav) }
        }

        compose.onNode(hasText(text(R.string.welcome_get_started)) and hasClickAction()).assertIsDisplayed()
        assertEquals(Routes.WELCOME, compose.runOnIdle { nav.currentDestination?.route })
    }

    @Test
    fun aDeletedReceiptClosesOntoTheListWhichOffersUndo() {
        lateinit var nav: NavHostController
        compose.setContent {
            nav = rememberNavController()
            NavHost(nav, startDestination = Routes.TRANSACTIONS) {
                composable(Routes.TRANSACTIONS) { Text("list") }
                composable(Routes.RECEIPT) { Text("receipt") }
            }
        }
        val store = FakeTransactionStore()
        val list = TransactionsViewModel(
            store, FakeMonthPlanSource(), FakeSyncControls(), FakeSettingsStore(), FakeNetworkStatus(), Clock.systemUTC(), CoroutineScope(Dispatchers.Unconfined),
        )
        compose.runOnIdle { nav.navigate(Routes.receipt("r1")) }

        // Opened from somewhere without the list: nothing happens, and the receipt screen deletes it itself.
        assertFalse(compose.runOnIdle { nav.closeReceiptDeleted(null, "r1", listOf("a", "b")) })
        assertEquals(Routes.RECEIPT, compose.runOnIdle { nav.currentDestination?.route })

        assertTrue(compose.runOnIdle { nav.closeReceiptDeleted(list, "r1", listOf("a", "b")) })
        assertEquals(Routes.TRANSACTIONS, compose.runOnIdle { nav.currentDestination?.route })
        // A second tap, the screen already gone: handled, and nothing else is popped.
        assertTrue(compose.runOnIdle { nav.closeReceiptDeleted(list, "r1", listOf("a", "b")) })
        assertEquals(listOf(Routes.TRANSACTIONS), compose.runOnIdle { nav.currentBackStack.value.mapNotNull { it.destination.route } })

        // The list holds the delete for its Undo window; it goes through when that ends.
        assertTrue(store.deleted.isEmpty())
        list.commitPendingDelete()
        assertEquals(listOf("a", "b"), store.deleted)
    }

    @Test
    fun aDeletedEntryClosesOntoTheListWhichOffersUndo() {
        lateinit var nav: NavHostController
        compose.setContent {
            nav = rememberNavController()
            NavHost(nav, startDestination = Routes.TRANSACTIONS) {
                composable(Routes.TRANSACTIONS) { Text("list") }
                composable(Routes.EDIT_ENTRY) { Text("form") }
            }
        }
        val store = FakeTransactionStore()
        val list = TransactionsViewModel(
            store, FakeMonthPlanSource(), FakeSyncControls(), FakeSettingsStore(), FakeNetworkStatus(), Clock.systemUTC(), CoroutineScope(Dispatchers.Unconfined),
        )
        compose.runOnIdle { nav.navigate(Routes.editEntry("c1")) }

        // Opened from somewhere without the list: nothing happens, and the form deletes it itself.
        assertFalse(compose.runOnIdle { nav.closeEntryDeleted(null, "c1") })
        assertEquals(Routes.EDIT_ENTRY, compose.runOnIdle { nav.currentDestination?.route })

        assertTrue(compose.runOnIdle { nav.closeEntryDeleted(list, "c1") })
        assertEquals(Routes.TRANSACTIONS, compose.runOnIdle { nav.currentDestination?.route })
        // A second tap, the form already gone: handled, and nothing else is popped.
        assertTrue(compose.runOnIdle { nav.closeEntryDeleted(list, "c1") })
        assertEquals(listOf(Routes.TRANSACTIONS), compose.runOnIdle { nav.currentBackStack.value.mapNotNull { it.destination.route } })

        // The list holds the delete for its Undo window; it goes through when that ends.
        assertTrue(store.deleted.isEmpty())
        list.commitPendingDelete()
        assertEquals(listOf("c1"), store.deleted)
    }

    @Test
    fun theFormClosesEvenWhenItsEntryIsNotResumed() {
        lateinit var nav: NavHostController
        compose.setContent {
            nav = rememberNavController()
            NavHost(nav, startDestination = Routes.TRANSACTIONS) {
                composable(Routes.TRANSACTIONS) { Text("list") }
                composable(Routes.MANUAL) { Text("form") }
            }
        }

        // Frozen clock: the enter transition never finishes, so the entry stays STARTED (what a Saved event that
        // arrives mid-transition or in the background meets). dropUnlessResumed drops the call in that state.
        compose.mainClock.autoAdvance = false
        compose.runOnIdle { nav.navigate(Routes.MANUAL) }
        compose.mainClock.advanceTimeByFrame()
        val state = compose.runOnIdle { nav.currentBackStackEntry!!.lifecycle.currentState }
        assertFalse("premise: the entry is not resumed", state == Lifecycle.State.RESUMED)

        compose.runOnIdle {
            nav.closeManual()
            nav.closeManual()
        }
        compose.mainClock.autoAdvance = true
        assertEquals(Routes.TRANSACTIONS, compose.runOnIdle { nav.currentDestination?.route })
    }

    @Test
    fun bottomBarSwitchesBetweenTheTwoTabs() {
        showApp()

        compose.onNodeWithText(text(R.string.nav_budgets)).performClick()
        // The first-plan screen waits for Room's first answer, which arrives from Room's own thread.
        compose.waitUntil(5_000) { compose.onAllNodesWithText(text(R.string.budgets_first_headline)).fetchSemanticsNodes().isNotEmpty() }
        compose.onNodeWithText(text(R.string.budgets_first_headline)).assertIsDisplayed()
        compose.onNodeWithText(text(R.string.transactions_empty_title)).assertDoesNotExist()

        compose.onNodeWithText(text(R.string.nav_transactions)).performClick()
        compose.waitUntil(5_000) { compose.onAllNodesWithText(text(R.string.transactions_empty_title)).fetchSemanticsNodes().isNotEmpty() }
        compose.onNodeWithText(text(R.string.transactions_empty_title)).assertIsDisplayed()
    }

    private fun showWithNav(): NavHostController {
        lateinit var nav: NavHostController
        compose.setContent {
            nav = rememberNavController()
            BudgetWiseTheme { AppNav(session = session.state.collectAsState().value, navController = nav) }
        }
        return nav
    }

    private fun routes(nav: NavHostController) = compose.runOnIdle { nav.currentBackStack.value.mapNotNull { it.destination.route } }

    @Test
    fun categoryBudgetEditorDecodesItsExactKeyAndReturnsToTheDetailOnSave() {
        val nav = showWithNav()
        val month = YearMonth.of(2026, 10)
        val category = "ကျောင်း / Books & fees?"
        compose.runOnIdle {
            nav.navigate(Routes.BUDGETS)
            nav.navigate(Routes.budgetTransactions(month, category))
            nav.navigate(Routes.budgetPlan(month, startSplit = true, selectedCategory = category))
        }
        assertEquals(true, compose.runOnIdle { nav.currentBackStackEntry?.arguments?.getBoolean(PlanEditorViewModel.ARG_START_SPLIT) })
        assertEquals(category, compose.runOnIdle { nav.currentBackStackEntry?.arguments?.getString(PlanEditorViewModel.ARG_SELECTED_CATEGORY) })
        compose.runOnIdle {
            nav.closePlanEditor()
            nav.closePlanEditor()
        }
        assertEquals(listOf(Routes.TRANSACTIONS, Routes.BUDGETS, Routes.BUDGET_TRANSACTIONS), routes(nav))
        assertEquals(category, compose.runOnIdle { nav.currentBackStackEntry?.arguments?.getString(BudgetTransactionsViewModel.ARG_CATEGORY) })
        // The real Hilt-created detail ViewModel must receive that same decoded key, not only the route Bundle.
        compose.onNodeWithText(category).assertIsDisplayed()
    }

    @Test
    fun everythingElseEditorKeepsCarryAndSplitArgumentsIndependent() {
        val nav = showWithNav()
        val month = YearMonth.of(2026, 10)
        assertEquals("budget_plan/2026-10?tickCarry=true", Routes.budgetPlan(month, tickCarry = true))
        compose.runOnIdle {
            nav.navigate(Routes.budgetPlan(month, startSplit = true, selectedCategory = ""))
        }
        assertEquals(true, compose.runOnIdle { nav.currentBackStackEntry?.arguments?.getBoolean(PlanEditorViewModel.ARG_START_SPLIT) })
        assertEquals(false, compose.runOnIdle { nav.currentBackStackEntry?.arguments?.getBoolean(PlanEditorViewModel.ARG_TICK_CARRY) })
        assertEquals("", compose.runOnIdle { nav.currentBackStackEntry?.arguments?.getString(PlanEditorViewModel.ARG_SELECTED_CATEGORY) })
    }

    @Test
    fun thePlanEditorIsFullScreenAndClosesBackToBudgets() {
        val nav = showWithNav()
        compose.onNodeWithText(text(R.string.nav_budgets)).performClick()

        assertEquals("budget_plan/2026-10", Routes.budgetPlan(YearMonth.of(2026, 10)))
        compose.runOnIdle { nav.navigate(Routes.budgetPlan(YearMonth.of(2026, 10))) { launchSingleTop = true } }

        assertEquals(Routes.BUDGET_PLAN, compose.runOnIdle { nav.currentDestination?.route })
        compose.onNodeWithText("October budget").assertIsDisplayed()
        // No bottom bar on the editor.
        compose.onNodeWithText(text(R.string.nav_transactions)).assertDoesNotExist()

        compose.onNodeWithContentDescription(text(R.string.action_close)).performClick()
        assertEquals(listOf(Routes.TRANSACTIONS, Routes.BUDGETS), routes(nav))
        compose.onNodeWithText(text(R.string.nav_transactions)).assertIsDisplayed()
    }

    @Test
    fun theEndCheckGoesOnToTheNextMonthsPlanInItsPlaceAndSavingLandsOnBudgets() {
        val nav = showWithNav()
        compose.onNodeWithText(text(R.string.nav_budgets)).performClick()

        assertEquals("month_end/2026-10", Routes.monthEnd(YearMonth.of(2026, 10)))
        compose.runOnIdle { nav.navigate(Routes.monthEnd(YearMonth.of(2026, 10))) }
        assertEquals(Routes.MONTH_END, compose.runOnIdle { nav.currentDestination?.route })
        compose.onNodeWithText("End of October").assertIsDisplayed()
        compose.onNodeWithText(text(R.string.nav_transactions)).assertDoesNotExist()

        compose.runOnIdle { nav.openPlanAfterCheck(YearMonth.of(2026, 11)) }
        assertEquals(listOf(Routes.TRANSACTIONS, Routes.BUDGETS, Routes.BUDGET_PLAN), routes(nav))
        assertEquals(true, compose.runOnIdle { nav.currentBackStackEntry?.arguments?.getBoolean("tickCarry") })
        compose.onNodeWithText("November budget").assertIsDisplayed()

        compose.runOnIdle {
            nav.closePlanEditor()
            // A second call, the editor already gone, does nothing.
            nav.closePlanEditor()
        }
        assertEquals(listOf(Routes.TRANSACTIONS, Routes.BUDGETS), routes(nav))
    }

    @Test
    fun homeCarryOpensTheCurrentMonthsTotalAndSavingReturnsToHome() {
        val nav = showWithNav()
        val title = text(R.string.home_carry_title)
        compose.waitUntil(5_000) { compose.onAllNodesWithText(title).fetchSemanticsNodes().isNotEmpty() }
        compose.onNodeWithText(title).performClick()

        assertEquals(Routes.BUDGET_PLAN, compose.runOnIdle { nav.currentDestination?.route })
        val args = compose.runOnIdle { nav.currentBackStackEntry!!.arguments!! }
        assertEquals(YearMonth.now().toString(), args.getString(PlanEditorViewModel.ARG_MONTH))
        assertFalse(args.getBoolean(PlanEditorViewModel.ARG_START_SPLIT))
        assertFalse(args.getBoolean(PlanEditorViewModel.ARG_TICK_CARRY))
        compose.runOnIdle { nav.closePlanEditor() }
        assertEquals(listOf(Routes.TRANSACTIONS), routes(nav))
    }

    private fun signedIn(user: UserInfo) = SessionState.SignedIn(user, Instant.now().plusSeconds(86_400 * 20L), false)

    private val otherUser = TestUser.copy(id = "u2", email = "ko@example.com")

    /**
     * Opens Budgets and leaves it for Transactions through the bottom bar, which saves its back stack (ViewModel included) to restore
     * later. Then the session goes through [between], [next] signs in the way LoginRoute does on success, and Budgets
     * is opened again. True when the saved Budgets entry came back.
     */
    private fun savedBudgetsComeBack(start: SessionState, between: List<SessionState>, next: UserInfo): Boolean {
        var state by mutableStateOf(start)
        lateinit var nav: NavHostController
        compose.setContent {
            nav = rememberNavController()
            BudgetWiseTheme { AppNav(session = state, navController = nav) }
        }

        compose.onNodeWithText(text(R.string.nav_budgets)).performClick()
        val firstBudgets = compose.runOnIdle { nav.currentBackStackEntry!!.id }
        compose.onNodeWithText(text(R.string.nav_transactions)).performClick()

        for (s in between) {
            compose.runOnIdle { state = s }
            compose.waitForIdle()
        }
        compose.runOnIdle {
            state = signedIn(next)
            nav.navigate(Routes.TRANSACTIONS) {
                popUpTo(nav.graph.id) { inclusive = true }
                launchSingleTop = true
            }
        }
        compose.onNodeWithText(text(R.string.nav_budgets)).performClick()

        return compose.runOnIdle {
            assertEquals(Routes.BUDGETS, nav.currentDestination?.route)
            nav.currentBackStackEntry!!.id == firstBudgets
        }
    }

    @Test
    fun signOutForgetsTheSavedTabState() {
        assertFalse(savedBudgetsComeBack(start = SessionState.Expired, between = listOf(SessionState.SignedOut), next = otherUser))
    }

    @Test
    fun anotherAccountAfterAnExpiredSessionGetsFreshTabs() {
        // AuthRepository switches accounts without a sign-out: Expired goes straight to SignedIn as someone else.
        assertFalse(savedBudgetsComeBack(start = signedIn(TestUser), between = listOf(SessionState.Expired), next = otherUser))
    }

    @Test
    fun anAccountSigningInOnAnExpiredStartGetsFreshTabs() {
        // The app started expired, so whose tabs these are is not known: they are not handed to whoever signs in.
        assertFalse(savedBudgetsComeBack(start = SessionState.Expired, between = emptyList(), next = otherUser))
    }

    @Test
    fun theSameAccountSigningInAgainKeepsItsTabs() {
        assertTrue(savedBudgetsComeBack(start = signedIn(TestUser), between = listOf(SessionState.Expired), next = TestUser))
    }

    @Test
    fun aMonthEndLinkLeadsToTheEndCheckOnlyForItsOwnAccount() {
        val october = YearMonth.of(2026, 10)
        val link = MonthEndLink(TestUser.id, october)

        assertEquals("month_end/2026-10", monthEndRouteFor(link, signedIn(TestUser)))
        assertEquals("month_end/2026-10", monthEndRouteFor(link, SessionState.SignedInOffline(TestUser)))
        assertEquals(Routes.BUDGETS, monthEndRouteFor(link, signedIn(otherUser)))
        assertEquals(Routes.BUDGETS, monthEndRouteFor(link, SessionState.SignedInOffline(otherUser)))
        // Expired cannot save a check; Budgets asks to sign in through its chip.
        assertEquals(Routes.BUDGETS, monthEndRouteFor(link, SessionState.Expired))
        assertEquals(null, monthEndRouteFor(link, SessionState.SignedOut))
    }

    @Test
    fun aMonthEndLinkAtLaunchOpensTheEndCheckOverBudgetsAndOneLaterFollowsToo() {
        val october = YearMonth.of(2026, 10)
        // A cold start: the link is there from the first frame.
        var link by mutableStateOf<MonthEndLink?>(MonthEndLink(TestUser.id, october))
        var handled = 0
        lateinit var nav: NavHostController
        compose.setContent {
            nav = rememberNavController()
            BudgetWiseTheme {
                AppNav(
                    session = signedIn(TestUser),
                    navController = nav,
                    monthEndLink = link,
                    onMonthEndLinkHandled = {
                        handled++
                        link = null
                    },
                )
            }
        }

        assertEquals(listOf(Routes.TRANSACTIONS, Routes.BUDGETS, Routes.MONTH_END), routes(nav))
        compose.onNodeWithText("End of October").assertIsDisplayed()
        assertEquals(1, handled)

        // Back from the check lands on Budgets.
        compose.onNodeWithContentDescription(text(R.string.action_close)).performClick()
        assertEquals(listOf(Routes.TRANSACTIONS, Routes.BUDGETS), routes(nav))

        // The app already open (onNewIntent): a link for another account on this phone opens Budgets.
        compose.runOnIdle { nav.navigate(Routes.SETTINGS) }
        compose.runOnIdle { link = MonthEndLink(otherUser.id, october) }
        compose.waitForIdle()
        assertEquals(listOf(Routes.TRANSACTIONS, Routes.BUDGETS), routes(nav))
        assertEquals(2, handled)
    }

    @Test
    fun signedOutAMonthEndLinkLeavesTheWelcomeScreen() {
        var handled = 0
        lateinit var nav: NavHostController
        compose.setContent {
            nav = rememberNavController()
            BudgetWiseTheme {
                AppNav(
                    session = SessionState.SignedOut,
                    navController = nav,
                    monthEndLink = MonthEndLink(TestUser.id, YearMonth.of(2026, 10)),
                    onMonthEndLinkHandled = { handled++ },
                )
            }
        }

        assertEquals(listOf(Routes.WELCOME), routes(nav))
        assertEquals(1, handled)
    }
}
