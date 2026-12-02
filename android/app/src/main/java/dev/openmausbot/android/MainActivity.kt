package dev.openmausbot.android

import android.content.Intent
import android.graphics.Color as AndroidColor
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import dev.openmausbot.android.state.AppAppearance
import dev.openmausbot.android.state.AppStore
import dev.openmausbot.android.state.ChatTarget
import dev.openmausbot.android.ui.chat.ChatConversationScreen
import dev.openmausbot.android.ui.screens.ConversationListScreen
import dev.openmausbot.android.ui.screens.PairingFlowScreen
import dev.openmausbot.android.ui.sheets.AppSettingsSheet
import dev.openmausbot.android.ui.sheets.BotComputerSheet
import dev.openmausbot.android.ui.sheets.BotModelSheet
import dev.openmausbot.android.ui.sheets.ComputerSheetTab
import dev.openmausbot.android.ui.sheets.ConnectedAppsSheet
import dev.openmausbot.android.ui.sheets.CreateBotSheet
import dev.openmausbot.android.ui.sheets.NewGroupSheet
import dev.openmausbot.android.ui.sheets.RoomSettingsSheet
import dev.openmausbot.android.ui.theme.OpenMausBotTheme

class MainActivity : ComponentActivity() {
    private lateinit var store: AppStore

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        store = AppStore(applicationContext)
        handleIntent(intent)
        store.bootstrap()

        setContent {
            val isDark = when (store.appearance) {
                AppAppearance.SYSTEM -> isSystemInDarkTheme()
                AppAppearance.DAYLIGHT -> false
                AppAppearance.MIDNIGHT -> true
            }
            LaunchedEffect(isDark) {
                enableEdgeToEdge(
                    statusBarStyle = if (isDark) {
                        SystemBarStyle.dark(AndroidColor.TRANSPARENT)
                    } else {
                        SystemBarStyle.light(AndroidColor.TRANSPARENT, AndroidColor.TRANSPARENT)
                    },
                    navigationBarStyle = if (isDark) {
                        SystemBarStyle.dark(AndroidColor.TRANSPARENT)
                    } else {
                        SystemBarStyle.light(AndroidColor.TRANSPARENT, AndroidColor.TRANSPARENT)
                    },
                )
            }

            OpenMausBotTheme(appearance = store.appearance) {
                OpenMausBotRoot(store = store)
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleIntent(intent)
    }

    override fun onStart() {
        super.onStart()
        store.onAppForeground()
    }

    override fun onStop() {
        super.onStop()
        store.onAppBackground()
    }

    override fun onDestroy() {
        store.stopAudioPlayback()
        super.onDestroy()
    }

    private fun handleIntent(intent: Intent?) {
        val data = intent?.dataString
        if (!data.isNullOrBlank()) {
            store.handleIncomingUri(data)
        }
    }
}

@Composable
private fun OpenMausBotRoot(store: AppStore) {
    if (!store.isPaired) {
        PairingFlowScreen(store = store)
        return
    }

    var activeChat by remember { mutableStateOf<ChatTarget?>(null) }
    var showSettings by remember { mutableStateOf(false) }
    var showCreateBot by remember { mutableStateOf(false) }
    var showNewGroup by remember { mutableStateOf(false) }
    var showConnectedApps by remember { mutableStateOf(false) }
    var roomSettingsGroupId by remember { mutableStateOf<String?>(null) }
    var modelSheetBotId by remember { mutableStateOf<String?>(null) }
    var computerSheetTarget by remember { mutableStateOf<Pair<String?, ComputerSheetTab>?>(null) }

    BackHandler(enabled = activeChat != null) {
        activeChat = null
    }

    AnimatedContent(
        targetState = activeChat,
        transitionSpec = {
            if (targetState != null) {
                (slideInHorizontally { it / 3 } + fadeIn()) togetherWith (slideOutHorizontally { -it / 5 } + fadeOut())
            } else {
                (slideInHorizontally { -it / 5 } + fadeIn()) togetherWith (slideOutHorizontally { it / 3 } + fadeOut())
            }
        },
        label = "rootNav",
    ) { target ->
        if (target == null) {
            ConversationListScreen(
                store = store,
                onOpenChat = { activeChat = it },
                onOpenSettings = { showSettings = true },
                onOpenCreateBot = { showCreateBot = true },
                onOpenNewGroup = { showNewGroup = true },
                onOpenConnectedApps = { showConnectedApps = true },
                onOpenRoomSettings = { roomSettingsGroupId = it },
                onOpenBotModel = { modelSheetBotId = it },
                onOpenBotComputer = { bid -> computerSheetTarget = bid to ComputerSheetTab.SCREEN },
            )
        } else {
            ChatConversationScreen(
                store = store,
                target = target,
                onBack = { activeChat = null },
                onOpenRoomSettings = { roomSettingsGroupId = it },
                onOpenBotModel = { modelSheetBotId = it },
                onOpenBotComputer = { bid, tab -> computerSheetTarget = bid to tab },
            )
        }
    }

    if (showSettings) {
        AppSettingsSheet(
            store = store,
            onDismiss = { showSettings = false },
            onOpenBotComputer = { bid, tab ->
                showSettings = false
                computerSheetTarget = bid to tab
            },
        )
    }
    if (showCreateBot) {
        CreateBotSheet(
            store = store,
            onDismiss = { showCreateBot = false },
            onCreated = { created ->
                showCreateBot = false
                activeChat = ChatTarget.Bot(created.id)
            },
            onSwitchToNewGroup = {
                showCreateBot = false
                showNewGroup = true
            },
        )
    }
    if (showNewGroup) {
        NewGroupSheet(
            store = store,
            onDismiss = { showNewGroup = false },
            onCreated = { created ->
                showNewGroup = false
                activeChat = ChatTarget.Group(created.id)
            },
        )
    }
    if (showConnectedApps) {
        ConnectedAppsSheet(store = store, onDismiss = { showConnectedApps = false })
    }
    roomSettingsGroupId?.let { gid ->
        RoomSettingsSheet(
            store = store,
            groupId = gid,
            onDismiss = { roomSettingsGroupId = null },
            onOpenBotModel = { bid ->
                roomSettingsGroupId = null
                modelSheetBotId = bid
            },
            onOpenBotComputer = { bid ->
                roomSettingsGroupId = null
                computerSheetTarget = bid to ComputerSheetTab.SCREEN
            },
        )
    }
    modelSheetBotId?.let { bid ->
        BotModelSheet(
            store = store,
            botId = bid,
            onDismiss = { modelSheetBotId = null },
        )
    }
    computerSheetTarget?.let { (bid, tab) ->
        BotComputerSheet(
            store = store,
            initialBotId = bid,
            initialTab = tab,
            onDismiss = { computerSheetTarget = null },
        )
    }
}
