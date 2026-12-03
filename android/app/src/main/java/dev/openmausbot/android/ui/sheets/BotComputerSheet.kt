package dev.openmausbot.android.ui.sheets

import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.rememberTransformableState
import androidx.compose.foundation.gestures.transformable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.ArrowBack
import androidx.compose.material.icons.rounded.ArrowDownward
import androidx.compose.material.icons.rounded.ArrowForward
import androidx.compose.material.icons.rounded.ArrowUpward
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.Bedtime
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Cloud
import androidx.compose.material.icons.rounded.DesktopWindows
import androidx.compose.material.icons.rounded.Dns
import androidx.compose.material.icons.rounded.Inventory2
import androidx.compose.material.icons.rounded.Keyboard
import androidx.compose.material.icons.rounded.Language
import androidx.compose.material.icons.rounded.OpenInFull
import androidx.compose.material.icons.rounded.OpenInNew
import androidx.compose.material.icons.rounded.PanTool
import androidx.compose.material.icons.rounded.Person
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.PowerSettingsNew
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.RestartAlt
import androidx.compose.material.icons.rounded.Shield
import androidx.compose.material.icons.rounded.Stop
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material.icons.rounded.VerifiedUser
import androidx.compose.material.icons.rounded.Warning
import androidx.compose.material.icons.rounded.WebAsset
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import dev.openmausbot.android.core.models.BotComputerControlSnapshot
import dev.openmausbot.android.core.models.BotComputerRow
import dev.openmausbot.android.core.models.BotComputerStatus
import dev.openmausbot.android.core.models.BrowserLiveEvent
import dev.openmausbot.android.core.models.LocalVmInventoryPayload
import dev.openmausbot.android.core.models.LocalVmStatus
import dev.openmausbot.android.core.models.ManagedBoatsPayload
import dev.openmausbot.android.core.models.ManagedVpsPayload
import dev.openmausbot.android.core.models.WireBot
import dev.openmausbot.android.state.AppStore
import dev.openmausbot.android.ui.components.BotMascotAvatar
import dev.openmausbot.android.ui.theme.LocalGrokColors
import dev.openmausbot.android.ui.theme.grokFloatingGlass
import dev.openmausbot.android.ui.theme.grokLiquidInteractive
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import java.util.UUID
import kotlin.math.roundToInt

enum class ComputerSheetTab(val title: String) {
    SCREEN("屏幕"),
    BROWSER("浏览器"),
    FLEET("全部云机"),
}

private data class ComputerPlaceOption(
    val id: String,
    val mode: String?,
    val title: String,
    val subtitle: String?,
    val icon: ImageVector,
)

/**
 * 1:1 复刻电脑版「Bot 屏幕与工作位置管理窗口」+「内置浏览器实时画面」+「全部云机总览」（与 iOS `BotComputerSheet.swift` 完整对齐）：
 * - 实时查看云端桌面 / VPS / 私有桌面 / 这台 Mac 桌面画面（SSE 实时帧 + 定时抓帧 + 点击全屏双指缩放）；
 * - 支持这台 Mac 只读投屏伴侣配置与最近工作快照回退；
 * - 完整接入原版内置浏览器 SSE 实时交互流（点击网页、滚轮上下滑、地址栏跳转、输入文字、接管/交还控制）；
 * - 全按钮搭载苹果液态玻璃「随指拉成椭圆」弹性动效。
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun BotComputerSheet(
    store: AppStore,
    initialBotId: String? = null,
    initialTab: ComputerSheetTab = ComputerSheetTab.SCREEN,
    onDismiss: () -> Unit,
) {
    val c = LocalGrokColors.current
    val context = LocalContext.current
    val haptic = LocalHapticFeedback.current
    val scope = rememberCoroutineScope()
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)

    var selectedBotId by remember(initialBotId) { mutableStateOf(initialBotId.orEmpty()) }
    var activeTab by remember(initialTab) { mutableStateOf(initialTab) }

    // 当前 Bot 屏幕与状态
    var loadingStatus by remember { mutableStateOf(false) }
    var computerStatus by remember { mutableStateOf<BotComputerStatus?>(null) }
    var localVmStatus by remember { mutableStateOf<LocalVmStatus?>(null) }
    var controlSnapshot by remember { mutableStateOf<BotComputerControlSnapshot?>(null) }
    var previewBitmap by remember { mutableStateOf<Bitmap?>(null) }
    var previewBadge by remember { mutableStateOf<String?>(null) }
    var capturingFrame by remember { mutableStateOf(false) }
    var actionBusyLabel by remember { mutableStateOf<String?>(null) }
    var errorMessage by remember { mutableStateOf<String?>(null) }
    var infoMessage by remember { mutableStateOf<String?>(null) }
    var fullscreenBitmap by remember { mutableStateOf<Bitmap?>(null) }
    var fullscreenTitle by remember { mutableStateOf("") }
    var pendingLocalAutoConfirm by remember { mutableStateOf(false) }
    val controlLeaseId = remember { UUID.randomUUID().toString() }

    // 这台 Mac 投屏设置
    var hostScreenConnected by remember { mutableStateOf(false) }
    var hostScreenLastError by remember { mutableStateOf<String?>(null) }
    var showHostBridgeConfig by remember { mutableStateOf(false) }
    var draftHostScreenUrl by remember { mutableStateOf(store.hostScreenUrl) }
    var draftHostScreenToken by remember { mutableStateOf(store.hostScreenToken) }
    var testingHostScreen by remember { mutableStateOf(false) }

    // 内置浏览器 SSE 实时交互流状态
    var browserBitmap by remember { mutableStateOf<Bitmap?>(null) }
    var browserDeviceWidth by remember { mutableIntStateOf(1280) }
    var browserDeviceHeight by remember { mutableIntStateOf(800) }
    var browserViewerId by remember { mutableStateOf<String?>(null) }
    var browserUrlText by remember { mutableStateOf("") }
    var browserControlling by remember { mutableStateOf(false) }
    var browserHeld by remember { mutableStateOf(false) }
    var browserWaitingReason by remember { mutableStateOf<String?>(null) }
    var browserErrorText by remember { mutableStateOf<String?>(null) }
    var browserStreamNonce by remember { mutableIntStateOf(0) }
    var browserConnecting by remember { mutableStateOf(false) }
    var showBrowserTypePrompt by remember { mutableStateOf(false) }
    var browserTypeInput by remember { mutableStateOf("") }
    var browserTypePressEnter by remember { mutableStateOf(true) }
    var browserBoxSize by remember { mutableStateOf(IntSize.Zero) }

    // 全部云机总览状态
    var loadingFleet by remember { mutableStateOf(false) }
    var overviewRows by remember { mutableStateOf<List<BotComputerRow>>(emptyList()) }
    var boatsPayload by remember { mutableStateOf<ManagedBoatsPayload?>(null) }
    var vpsPayload by remember { mutableStateOf<ManagedVpsPayload?>(null) }
    var localVmInventory by remember { mutableStateOf<LocalVmInventoryPayload?>(null) }

    // 真实 Chrome 资料驻留新增槽位弹窗
    var showCreateChromeSlotDialog by remember { mutableStateOf(false) }
    var draftChromeSlotLabel by remember { mutableStateOf("") }
    var draftChromeSlotId by remember { mutableStateOf("") }
    var draftChromeSlotAutoBind by remember { mutableStateOf(true) }

    DisposableEffect(Unit) {
        store.setLiveScreensEnabled(true)
        onDispose {
            store.setLiveScreensEnabled(false)
        }
    }

    val bot: WireBot? = remember(selectedBotId, store.bots, store.heroBot) {
        if (selectedBotId.isNotEmpty()) {
            store.bots.firstOrNull { it.id == selectedBotId }
        } else {
            null
        } ?: store.heroBot ?: store.bots.firstOrNull()
    }

    val resolvedSurface = remember(bot?.computer, computerStatus?.surface) {
        val explicit = bot?.computer
        if (!explicit.isNullOrEmpty()) explicit else (computerStatus?.surface ?: "auto")
    }
    val currentCloudBackend = bot?.cloudBackend ?: computerStatus?.backend ?: "box"
    val isCloudReady = remember(resolvedSurface, currentCloudBackend, computerStatus) {
        if (resolvedSurface != "cloud") false
        else if (currentCloudBackend == "vps") computerStatus?.ready == true
        else {
            val st = (computerStatus?.box?.state ?: computerStatus?.state).orEmpty().lowercase()
            st in setOf("running", "ready", "started", "active")
        }
    }
    val isVmReady = resolvedSurface == "vm" && localVmStatus?.ready == true
    val isLocalSurface = resolvedSurface == "local"
    val canCaptureLiveScreen = isCloudReady || isVmReady
    val isControlHeld = controlSnapshot?.held == true
    val cloudConfigured = (store.serverComputerConfig?.box?.configured == true) ||
        (store.serverComputerConfig?.box?.included == true) ||
        (store.serverComputerConfig?.vps?.configured == true) ||
        (computerStatus?.configured == true)

    val sseLiveBitmap = bot?.let { store.liveScreenFramesByBot[it.id]?.bitmap }
    val displayedScreenBitmap = if (canCaptureLiveScreen || isLocalSurface) {
        previewBitmap ?: sseLiveBitmap
    } else {
        sseLiveBitmap ?: previewBitmap
    }

    suspend fun captureFrame(targetBot: WireBot, vmMode: Boolean, silent: Boolean) {
        capturingFrame = true
        try {
            val bmp = if (vmMode) {
                store.captureBotLocalVmScreenshot(targetBot.id, targetBot.threadId)
            } else {
                store.captureBotComputerScreenshot(targetBot.id, targetBot.threadId)
            }
            if (bmp != null) {
                previewBitmap = bmp
                previewBadge = if (vmMode) "私有桌面实时画面" else "云端桌面实时画面"
                if (!silent) errorMessage = null
            }
        } catch (e: Throwable) {
            if (!silent) {
                errorMessage = "获取实时画面失败：${e.localizedMessage ?: "请稍后重试"}"
            }
        } finally {
            capturingFrame = false
        }
    }

    suspend fun captureHostScreenFrame(targetBot: WireBot, silent: Boolean) {
        capturingFrame = true
        try {
            val bmp = store.captureHostScreen()
            if (bmp != null) {
                previewBitmap = bmp
                previewBadge = "Mac 实时桌面"
                hostScreenConnected = true
                hostScreenLastError = null
                if (!silent) {
                    errorMessage = null
                    infoMessage = "已连接 Mac 实时桌面"
                }
                return
            }
        } catch (e: Throwable) {
            hostScreenConnected = false
            hostScreenLastError = e.localizedMessage ?: "未检测到投屏伴侣服务"
            if (!silent) {
                errorMessage = "未能连接 Mac 桌面投屏：${e.localizedMessage ?: "请检查投屏伴侣是否启动"}"
            }
        } finally {
            capturingFrame = false
        }

        if (previewBitmap == null) {
            val snap = store.latestScreenMessage(targetBot.threadId)
            if (snap != null) {
                val inlineBmp = snap.png?.takeIf { it.isNotEmpty() }?.let { store.decodeBase64Bitmap(it) }
                val bmp = inlineBmp ?: store.loadBitmap(store.screenMessageImagePath(targetBot.threadId, snap.id))
                if (bmp != null) {
                    previewBitmap = bmp
                    previewBadge = "最近工作快照"
                }
            }
        }
    }

    suspend fun reloadBotComputerState(alsoCapture: Boolean) {
        val targetBot = bot ?: return
        loadingStatus = true
        errorMessage = null
        try {
            val pair = coroutineScope {
                val compDef = async { runCatching { store.fetchBotComputerStatus(targetBot.id, targetBot.threadId) }.getOrNull() }
                val ctrlDef = async { runCatching { store.fetchBotComputerControl(targetBot.id, targetBot.threadId) }.getOrNull() }
                compDef.await() to ctrlDef.await()
            }
            val comp = pair.first
            computerStatus = comp
            controlSnapshot = pair.second

            val effective = targetBot.computer?.takeIf { it.isNotEmpty() } ?: comp?.surface ?: "auto"
            val vm = if (effective == "vm") {
                runCatching { store.fetchBotLocalVmStatus(targetBot.id, targetBot.threadId) }.getOrNull()
            } else null
            localVmStatus = vm

            val backend = targetBot.cloudBackend ?: comp?.backend ?: "box"
            val cloudReadyNow = if (effective != "cloud") false
            else if (backend == "vps") comp?.ready == true
            else (comp?.box?.state ?: comp?.state).orEmpty().lowercase() in setOf("running", "ready", "started", "active")
            val vmReadyNow = effective == "vm" && vm?.ready == true

            if (alsoCapture && (cloudReadyNow || vmReadyNow)) {
                captureFrame(targetBot, vmMode = vmReadyNow, silent = true)
            } else if (alsoCapture && effective == "local") {
                captureHostScreenFrame(targetBot, silent = true)
            } else if (!cloudReadyNow && !vmReadyNow && effective != "local") {
                previewBitmap = null
                previewBadge = null
            }
        } finally {
            loadingStatus = false
        }
    }

    suspend fun postBrowserAction(body: JsonObject) {
        val targetBot = bot ?: return
        try {
            store.sendBrowserAction(targetBot.id, targetBot.threadId, body)
        } catch (e: Throwable) {
            browserErrorText = e.localizedMessage ?: "浏览器操作失败"
        }
    }

    suspend fun postBrowserSimpleAction(type: String) {
        val vid = browserViewerId
        postBrowserAction(
            buildJsonObject {
                put("type", type)
                if (!vid.isNullOrEmpty()) put("viewerId", vid)
            }
        )
    }

    suspend fun sendBrowserClick(x: Int, y: Int) {
        val vid = browserViewerId
        postBrowserAction(
            buildJsonObject {
                put("type", "input_mouse")
                put("event", "mousePressed")
                put("x", x)
                put("y", y)
                put("button", "left")
                put("clickCount", 1)
                if (!vid.isNullOrEmpty()) put("viewerId", vid)
            }
        )
        postBrowserAction(
            buildJsonObject {
                put("type", "input_mouse")
                put("event", "mouseReleased")
                put("x", x)
                put("y", y)
                put("button", "left")
                put("clickCount", 1)
                if (!vid.isNullOrEmpty()) put("viewerId", vid)
            }
        )
    }

    suspend fun sendBrowserWheel(deltaY: Int) {
        val vid = browserViewerId
        postBrowserAction(
            buildJsonObject {
                put("type", "input_mouse")
                put("event", "mouseWheel")
                put("x", browserDeviceWidth / 2)
                put("y", browserDeviceHeight / 2)
                put("deltaX", 0)
                put("deltaY", deltaY)
                if (!vid.isNullOrEmpty()) put("viewerId", vid)
            }
        )
    }

    suspend fun sendBrowserTypedText(text: String, pressEnter: Boolean) {
        val vid = browserViewerId
        if (text.isNotEmpty()) {
            postBrowserAction(
                buildJsonObject {
                    put("type", "input_keyboard")
                    put("event", "char")
                    put("text", text)
                    if (!vid.isNullOrEmpty()) put("viewerId", vid)
                }
            )
        }
        if (pressEnter) {
            postBrowserAction(
                buildJsonObject {
                    put("type", "input_keyboard")
                    put("event", "keyDown")
                    put("key", "Enter")
                    put("code", "Enter")
                    if (!vid.isNullOrEmpty()) put("viewerId", vid)
                }
            )
            postBrowserAction(
                buildJsonObject {
                    put("type", "input_keyboard")
                    put("event", "keyUp")
                    put("key", "Enter")
                    put("code", "Enter")
                    if (!vid.isNullOrEmpty()) put("viewerId", vid)
                }
            )
        }
    }

    suspend fun reloadFleetInventory() {
        loadingFleet = true
        try {
            coroutineScope {
                val rDef = async { runCatching { store.fetchBotComputersOverview() }.getOrNull() }
                val bDef = async { runCatching { store.fetchManagedBoats() }.getOrNull() }
                val vDef = async { runCatching { store.fetchManagedVps() }.getOrNull() }
                val lDef = async { runCatching { store.fetchLocalVmInventory() }.getOrNull() }
                overviewRows = rDef.await()?.rows.orEmpty()
                boatsPayload = bDef.await()
                vpsPayload = vDef.await()
                localVmInventory = lDef.await()
            }
        } finally {
            loadingFleet = false
        }
    }

    suspend fun applyPlaceSelection(mode: String?, acknowledgeLocalAuto: Boolean) {
        val targetBot = bot ?: return
        actionBusyLabel = "正在切换工作位置…"
        errorMessage = null
        infoMessage = null
        try {
            store.updateBotComputer(
                botId = targetBot.id,
                computer = mode,
                clearComputer = mode == null,
                browser = if (mode == "browser") true else null,
                acknowledgeLocalAuto = if (acknowledgeLocalAuto) true else null,
            )
            previewBitmap = null
            previewBadge = null
            reloadBotComputerState(alsoCapture = true)
        } catch (e: Throwable) {
            errorMessage = e.localizedMessage ?: "切换失败"
        } finally {
            actionBusyLabel = null
        }
    }

    suspend fun switchCloudBackend(backend: String) {
        val targetBot = bot ?: return
        actionBusyLabel = "正在切换云电脑后端…"
        errorMessage = null
        try {
            store.updateBotComputer(botId = targetBot.id, cloudBackend = backend)
            previewBitmap = null
            previewBadge = null
            reloadBotComputerState(alsoCapture = true)
        } catch (e: Throwable) {
            errorMessage = e.localizedMessage ?: "切换失败"
        } finally {
            actionBusyLabel = null
        }
    }

    suspend fun toggleBrowser(enabled: Boolean) {
        val targetBot = bot ?: return
        actionBusyLabel = "正在更新浏览器设置…"
        errorMessage = null
        try {
            store.updateBotComputer(botId = targetBot.id, browser = enabled)
        } catch (e: Throwable) {
            errorMessage = e.localizedMessage ?: "更新失败"
        } finally {
            actionBusyLabel = null
        }
    }

    suspend fun bindBotToChromeHome(mcpName: String, label: String) {
        val targetBot = bot ?: return
        actionBusyLabel = "正在让 ${targetBot.name} 住进专属 Chrome…"
        errorMessage = null
        infoMessage = null
        try {
            store.assignBotToChromeHome(botId = targetBot.id, mcpServerName = mcpName, disablePhysicalMouse = true)
            previewBitmap = null
            previewBadge = null
            infoMessage = "已将 ${targetBot.name} 住进「$label」，物理鼠标已自动关闭（零抢鼠标）"
            reloadBotComputerState(alsoCapture = false)
        } catch (e: Throwable) {
            errorMessage = e.localizedMessage ?: "绑定失败"
        } finally {
            actionBusyLabel = null
        }
    }

    suspend fun unbindBotChromeHome() {
        val targetBot = bot ?: return
        actionBusyLabel = "正在解除 Chrome 驻留…"
        errorMessage = null
        infoMessage = null
        try {
            store.releaseBotFromChromeHome(botId = targetBot.id, restoreComputer = null)
            infoMessage = "已解除 ${targetBot.name} 的 Chrome 资料驻留，工作位置已切回「自动」"
            reloadBotComputerState(alsoCapture = false)
        } catch (e: Throwable) {
            errorMessage = e.localizedMessage ?: "解绑失败"
        } finally {
            actionBusyLabel = null
        }
    }

    suspend fun bindBotToNativeBrowserProfile(profileId: String?, displayName: String) {
        val targetBot = bot ?: return
        actionBusyLabel = "正在切换内置浏览器资料…"
        errorMessage = null
        infoMessage = null
        try {
            store.assignBotToNativeBrowserProfile(botId = targetBot.id, profileId = profileId)
            previewBitmap = null
            previewBadge = null
            infoMessage = "已为 ${targetBot.name} 启用原生浏览器「$displayName」（零抢鼠标）"
            reloadBotComputerState(alsoCapture = false)
        } catch (e: Throwable) {
            errorMessage = e.localizedMessage ?: "切换失败"
        } finally {
            actionBusyLabel = null
        }
    }

    suspend fun createAndOptionallyBindChromeSlot(slotRaw: String, label: String, autoBind: Boolean) {
        actionBusyLabel = "正在创建 Chrome 资料槽…"
        errorMessage = null
        infoMessage = null
        try {
            val created = store.createChromeHomeSlotFromMobile(slotRaw = slotRaw, label = label)
            val targetBot = bot
            if (autoBind && targetBot != null) {
                store.assignBotToChromeHome(botId = targetBot.id, mcpServerName = created.name, disablePhysicalMouse = true)
                infoMessage = "已新建「${created.chromeHomeLabel}」并让 ${targetBot.name} 住进此槽（零抢鼠标）"
                reloadBotComputerState(alsoCapture = false)
            } else {
                infoMessage = "已新建 Chrome 资料槽「${created.chromeHomeLabel}」"
            }
        } catch (e: Throwable) {
            errorMessage = e.localizedMessage ?: "创建失败"
        } finally {
            actionBusyLabel = null
        }
    }

    suspend fun runCloudAction(action: String, busyText: String, doneText: String, captureAfter: Boolean) {
        val targetBot = bot ?: return
        actionBusyLabel = busyText
        errorMessage = null
        infoMessage = null
        try {
            val st = store.runBotComputerAction(targetBot.id, action)
            computerStatus = st
            if (!captureAfter) {
                previewBitmap = null
                previewBadge = null
            }
            infoMessage = doneText
            reloadBotComputerState(alsoCapture = captureAfter)
        } catch (e: Throwable) {
            errorMessage = e.localizedMessage ?: "操作失败"
        } finally {
            actionBusyLabel = null
        }
    }

    suspend fun runLocalVmLifecycle(action: String, sharedMode: Boolean) {
        val targetBot = bot ?: return
        actionBusyLabel = if (action == "stop") "正在停止私有桌面…" else "正在启动私有桌面…"
        errorMessage = null
        infoMessage = null
        try {
            val st = store.runBotLocalVmAction(targetBot.id, action, sharedMode)
            localVmStatus = st
            if (action == "stop") {
                previewBitmap = null
                previewBadge = null
            }
            reloadBotComputerState(alsoCapture = action != "stop")
        } catch (e: Throwable) {
            errorMessage = e.localizedMessage ?: "操作失败"
        } finally {
            actionBusyLabel = null
        }
    }

    suspend fun toggleTakeControl(take: Boolean) {
        val targetBot = bot ?: return
        actionBusyLabel = if (take) "正在接管控制权…" else "正在交还控制权…"
        errorMessage = null
        try {
            controlSnapshot = store.setBotComputerControl(
                botId = targetBot.id,
                threadId = targetBot.threadId,
                action = if (take) "take" else "release",
                controlLeaseId = controlLeaseId,
            )
        } catch (e: Throwable) {
            errorMessage = e.localizedMessage ?: "控制切换失败"
        } finally {
            actionBusyLabel = null
        }
    }

    suspend fun openRemoteDesktop() {
        val targetBot = bot ?: return
        actionBusyLabel = "正在打开远程桌面…"
        errorMessage = null
        try {
            if (!isControlHeld) {
                controlSnapshot = store.setBotComputerControl(
                    botId = targetBot.id,
                    threadId = targetBot.threadId,
                    action = "take",
                    controlLeaseId = controlLeaseId,
                )
            }
            val url = if (isVmReady) {
                store.joinBotLocalVmUrl(targetBot.id, targetBot.threadId, controlLeaseId)
            } else {
                store.joinBotComputerUrl(targetBot.id, targetBot.threadId)
            }
            if (!url.isNullOrEmpty()) {
                val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                context.startActivity(intent)
            } else {
                errorMessage = "服务端未返回远程桌面地址"
            }
        } catch (e: Throwable) {
            errorMessage = e.localizedMessage ?: "打开远程桌面失败"
        } finally {
            actionBusyLabel = null
        }
    }

    LaunchedEffect(selectedBotId, activeTab) {
        if (selectedBotId.isEmpty()) {
            val first = store.heroBot ?: store.bots.firstOrNull()
            if (first != null) selectedBotId = first.id
        }
        store.loadBrowserIsolationState()
        when (activeTab) {
            ComputerSheetTab.SCREEN -> reloadBotComputerState(alsoCapture = true)
            ComputerSheetTab.BROWSER -> Unit
            ComputerSheetTab.FLEET -> reloadFleetInventory()
        }
    }

    // 云端桌面 / 私有桌面定时抓帧
    LaunchedEffect(selectedBotId, activeTab, canCaptureLiveScreen, isVmReady, bot?.isWorking) {
        val targetBot = bot ?: return@LaunchedEffect
        if (activeTab != ComputerSheetTab.SCREEN || !canCaptureLiveScreen) return@LaunchedEffect
        while (isActive) {
            val intervalMs = if (targetBot.isWorking) 3_000L else 14_000L
            delay(intervalMs)
            captureFrame(targetBot, vmMode = isVmReady, silent = true)
        }
    }

    // 这台 Mac 实时投屏轮询
    LaunchedEffect(selectedBotId, activeTab, isLocalSurface, store.hostScreenUrl, store.hostScreenToken, bot?.isWorking) {
        val targetBot = bot ?: return@LaunchedEffect
        if (activeTab != ComputerSheetTab.SCREEN || !isLocalSurface) return@LaunchedEffect
        captureHostScreenFrame(targetBot, silent = true)
        while (isActive) {
            val intervalMs = if (hostScreenConnected) {
                if (targetBot.isWorking) 1_400L else 2_800L
            } else {
                7_500L
            }
            delay(intervalMs)
            captureHostScreenFrame(targetBot, silent = true)
        }
    }

    // 内置浏览器 SSE 实时流
    LaunchedEffect(selectedBotId, activeTab, browserStreamNonce) {
        val targetBot = bot ?: return@LaunchedEffect
        if (activeTab != ComputerSheetTab.BROWSER) return@LaunchedEffect
        browserConnecting = true
        browserErrorText = null
        browserWaitingReason = null
        val flow = store.openBrowserLiveStream(targetBot.id, targetBot.threadId)
        if (flow == null) {
            browserConnecting = false
            browserErrorText = "尚未连接到服务器"
            return@LaunchedEffect
        }
        runCatching {
            flow.collect { event ->
                browserConnecting = false
                when (event) {
                    is BrowserLiveEvent.Ready -> {
                        browserViewerId = event.viewerId
                        browserErrorText = null
                    }
                    is BrowserLiveEvent.Frame -> {
                        browserDeviceWidth = event.deviceWidth
                        browserDeviceHeight = event.deviceHeight
                        browserWaitingReason = null
                        browserErrorText = null
                        val bmp = store.decodeBase64Bitmap(event.data)
                        if (bmp != null) {
                            browserBitmap = bmp
                        }
                        val vid = browserViewerId
                        if (!vid.isNullOrEmpty()) {
                            scope.launch {
                                runCatching {
                                    store.sendBrowserAction(
                                        targetBot.id,
                                        targetBot.threadId,
                                        buildJsonObject {
                                            put("type", "ack")
                                            put("viewerId", vid)
                                            put("seq", event.seq)
                                        }
                                    )
                                }
                            }
                        }
                    }
                    is BrowserLiveEvent.Control -> {
                        browserHeld = event.held
                        browserControlling = event.controlling
                    }
                    is BrowserLiveEvent.Url -> {
                        if (event.url.isNotEmpty()) browserUrlText = event.url
                    }
                    is BrowserLiveEvent.Tabs -> Unit
                    is BrowserLiveEvent.Waiting -> {
                        browserWaitingReason = event.reason
                    }
                    is BrowserLiveEvent.Error -> {
                        browserErrorText = event.message
                    }
                    BrowserLiveEvent.Heartbeat -> Unit
                }
            }
        }.onFailure { err ->
            browserConnecting = false
            if (isActive) {
                browserErrorText = err.localizedMessage ?: "浏览器实时画面连接中断"
            }
        }
    }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = c.appBackground,
        dragHandle = null,
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .navigationBarsPadding()
                .padding(bottom = 12.dp),
        ) {
            // 顶部居中圆角分段胶囊（屏幕 / 浏览器 / 全部云机）+ 苹果液态玻璃拉扯动效
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 14.dp, vertical = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Box(
                    modifier = Modifier
                        .size(34.dp)
                        .grokLiquidInteractive(freeDrag = true) {
                            scope.launch {
                                store.loadBrowserIsolationState()
                                when (activeTab) {
                                    ComputerSheetTab.SCREEN -> reloadBotComputerState(alsoCapture = true)
                                    ComputerSheetTab.BROWSER -> browserStreamNonce++
                                    ComputerSheetTab.FLEET -> reloadFleetInventory()
                                }
                            }
                        }
                        .grokFloatingGlass(CircleShape),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Refresh,
                        contentDescription = "刷新",
                        tint = c.secondaryInk,
                        modifier = Modifier.size(18.dp),
                    )
                }

                Spacer(modifier = Modifier.weight(1f))

                Row(
                    modifier = Modifier
                        .grokFloatingGlass(CircleShape)
                        .padding(3.dp),
                    horizontalArrangement = Arrangement.spacedBy(3.dp),
                ) {
                    for (tab in ComputerSheetTab.entries) {
                        val active = activeTab == tab
                        Row(
                            modifier = Modifier
                                .grokLiquidInteractive(freeDrag = true, pressScale = 1.06f, maxStretch = 0.22f, maxShiftDp = 6f) {
                                    activeTab = tab
                                }
                                .then(
                                    if (active) {
                                        Modifier.shadow(2.dp, CircleShape, ambientColor = Color.Black.copy(alpha = 0.08f))
                                    } else Modifier
                                )
                                .clip(CircleShape)
                                .background(if (active) c.appBackground else Color.Transparent)
                                .padding(horizontal = 11.dp, vertical = 6.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(4.dp),
                        ) {
                            Text(
                                text = tab.title,
                                fontSize = 13.sp,
                                fontWeight = if (active) FontWeight.SemiBold else FontWeight.Medium,
                                color = if (active) c.primaryInk else c.secondaryInk,
                                maxLines = 1,
                            )
                            if (tab == ComputerSheetTab.SCREEN && (bot?.isWorking == true || isControlHeld || isCloudReady || isVmReady || hostScreenConnected)) {
                                Box(
                                    modifier = Modifier
                                        .size(5.5.dp)
                                        .clip(CircleShape)
                                        .background(c.success),
                                )
                            } else if (tab == ComputerSheetTab.BROWSER && (browserBitmap != null || browserControlling)) {
                                Box(
                                    modifier = Modifier
                                        .size(5.5.dp)
                                        .clip(CircleShape)
                                        .background(if (browserControlling) c.accent else c.success),
                                )
                            }
                        }
                    }
                }

                Spacer(modifier = Modifier.weight(1f))

                Box(
                    modifier = Modifier
                        .size(34.dp)
                        .grokLiquidInteractive(freeDrag = true, onClick = onDismiss)
                        .grokFloatingGlass(CircleShape),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Close,
                        contentDescription = "关闭",
                        tint = c.secondaryInk,
                        modifier = Modifier.size(18.dp),
                    )
                }
            }

            when (activeTab) {
                ComputerSheetTab.SCREEN -> {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .verticalScroll(rememberScrollState())
                            .padding(horizontal = 16.dp, vertical = 4.dp),
                        verticalArrangement = Arrangement.spacedBy(14.dp),
                    ) {
                        if (bot != null) {
                            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Row(
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(7.dp),
                                    ) {
                                        BotMascotAvatar(
                                            bot = bot,
                                            store = store,
                                            size = 20.dp,
                                            working = bot.isWorking,
                                        )
                                        Text(
                                            text = "${bot.name} 的屏幕",
                                            fontSize = 14.sp,
                                            fontWeight = FontWeight.Medium,
                                            color = c.secondaryInk,
                                        )
                                    }
                                    Spacer(modifier = Modifier.weight(1f))
                                    if (isControlHeld) {
                                        Row(
                                            verticalAlignment = Alignment.CenterVertically,
                                            horizontalArrangement = Arrangement.spacedBy(5.dp),
                                        ) {
                                            Box(modifier = Modifier.size(6.dp).clip(CircleShape).background(c.success))
                                            Text("已接管控制", fontSize = 12.sp, fontWeight = FontWeight.Medium, color = c.primaryInk)
                                        }
                                    } else if (isLocalSurface && hostScreenConnected) {
                                        Row(
                                            verticalAlignment = Alignment.CenterVertically,
                                            horizontalArrangement = Arrangement.spacedBy(5.dp),
                                        ) {
                                            Box(modifier = Modifier.size(6.dp).clip(CircleShape).background(c.success))
                                            Text("Mac 实时桌面", fontSize = 12.sp, fontWeight = FontWeight.Medium, color = c.primaryInk)
                                        }
                                    } else {
                                        val badgeLabel = if (bot.isUsingRealChromeHome && bot.computer != "local") {
                                            val lbl = store.chromeHomeDisplayLabel(bot)
                                            if (lbl.isEmpty()) "Chrome 驻留" else "Chrome · $lbl"
                                        } else {
                                            surfaceBadgeText(resolvedSurface, currentCloudBackend)
                                        }
                                        Text(
                                            text = badgeLabel,
                                            fontSize = 12.sp,
                                            color = c.tertiaryInk,
                                        )
                                    }
                                }

                                Box(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .aspectRatio(16f / 10f)
                                        .clip(RoundedCornerShape(16.dp))
                                        .background(c.cardSurface)
                                        .border(
                                            width = if (isControlHeld) 1.6.dp else 0.7.dp,
                                            color = if (isControlHeld) c.accent else c.hairline,
                                            shape = RoundedCornerShape(16.dp),
                                        ),
                                    contentAlignment = Alignment.Center,
                                ) {
                                    val bmp = displayedScreenBitmap
                                    if (bmp != null) {
                                        Box(
                                            modifier = Modifier
                                                .fillMaxSize()
                                                .grokLiquidInteractive(freeDrag = false, pressScale = 1.02f, maxStretch = 0.08f, maxShiftDp = 4f) {
                                                    fullscreenBitmap = bmp
                                                    fullscreenTitle = "${bot.name} 的屏幕"
                                                },
                                        ) {
                                            Image(
                                                bitmap = bmp.asImageBitmap(),
                                                contentDescription = "${bot.name} 的屏幕",
                                                contentScale = ContentScale.Fit,
                                                modifier = Modifier.fillMaxSize(),
                                            )
                                            previewBadge?.takeIf { it.isNotEmpty() }?.let { badge ->
                                                Row(
                                                    modifier = Modifier
                                                        .align(Alignment.TopStart)
                                                        .padding(10.dp)
                                                        .clip(CircleShape)
                                                        .background(Color.Black.copy(alpha = 0.60f))
                                                        .padding(horizontal = 8.5.dp, vertical = 4.5.dp),
                                                    verticalAlignment = Alignment.CenterVertically,
                                                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                                                ) {
                                                    if (hostScreenConnected || canCaptureLiveScreen) {
                                                        Box(modifier = Modifier.size(5.5.dp).clip(CircleShape).background(c.success))
                                                    }
                                                    Text(badge, fontSize = 10.5.sp, fontWeight = FontWeight.Medium, color = Color.White)
                                                }
                                            }
                                            Row(
                                                modifier = Modifier
                                                    .align(Alignment.TopEnd)
                                                    .padding(10.dp)
                                                    .clip(CircleShape)
                                                    .background(Color.Black.copy(alpha = 0.62f))
                                                    .padding(horizontal = 9.dp, vertical = 5.dp),
                                                verticalAlignment = Alignment.CenterVertically,
                                                horizontalArrangement = Arrangement.spacedBy(4.dp),
                                            ) {
                                                if (capturingFrame) {
                                                    CircularProgressIndicator(strokeWidth = 1.6.dp, color = Color.White, modifier = Modifier.size(11.dp))
                                                } else {
                                                    Icon(Icons.Rounded.OpenInFull, contentDescription = null, tint = Color.White, modifier = Modifier.size(12.dp))
                                                }
                                                Text("全屏查看", fontSize = 11.sp, fontWeight = FontWeight.Medium, color = Color.White)
                                            }
                                        }
                                    } else {
                                        ScreenPlaceholderBody(
                                            bot = bot,
                                            resolvedSurface = resolvedSurface,
                                            currentCloudBackend = currentCloudBackend,
                                            chromeHomeLabel = store.chromeHomeDisplayLabel(bot),
                                            computerStatus = computerStatus,
                                            localVmStatus = localVmStatus,
                                            loadingStatus = loadingStatus,
                                            actionBusyLabel = actionBusyLabel,
                                            canCaptureLiveScreen = canCaptureLiveScreen,
                                            capturingFrame = capturingFrame,
                                            hostScreenError = hostScreenLastError,
                                            onOpenHostConfig = {
                                                draftHostScreenUrl = store.hostScreenUrl
                                                draftHostScreenToken = store.hostScreenToken
                                                showHostBridgeConfig = true
                                            },
                                            onOpenBrowserTab = { activeTab = ComputerSheetTab.BROWSER },
                                            onProvisionCloud = {
                                                scope.launch {
                                                    runCloudAction(
                                                        action = "provision",
                                                        busyText = "正在启动 / 唤醒云端桌面…",
                                                        doneText = "云端桌面已就绪",
                                                        captureAfter = true,
                                                    )
                                                }
                                            },
                                            onLocalVmAction = { action, shared ->
                                                scope.launch { runLocalVmLifecycle(action, shared) }
                                            },
                                        )
                                    }
                                }
                            }

                            // 错误条 & 提示条
                            errorMessage?.takeIf { it.isNotEmpty() }?.let { err ->
                                Row(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clip(RoundedCornerShape(12.dp))
                                        .background(c.danger.copy(alpha = 0.10f))
                                        .padding(horizontal = 12.dp, vertical = 9.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                                ) {
                                    Icon(Icons.Rounded.Warning, contentDescription = null, tint = c.danger, modifier = Modifier.size(16.dp))
                                    Text(err, fontSize = 12.5.sp, color = c.danger, modifier = Modifier.weight(1f))
                                    Box(
                                        modifier = Modifier
                                            .size(22.dp)
                                            .grokLiquidInteractive(freeDrag = false) { errorMessage = null },
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        Icon(Icons.Rounded.Close, contentDescription = "关闭", tint = c.danger.copy(alpha = 0.7f), modifier = Modifier.size(16.dp))
                                    }
                                }
                            }

                            infoMessage?.takeIf { it.isNotEmpty() }?.let { info ->
                                Row(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clip(RoundedCornerShape(12.dp))
                                        .background(c.cardSurface)
                                        .padding(horizontal = 12.dp, vertical = 9.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                                ) {
                                    Icon(Icons.Rounded.CheckCircle, contentDescription = null, tint = c.success, modifier = Modifier.size(16.dp))
                                    Text(info, fontSize = 12.5.sp, color = c.secondaryInk, modifier = Modifier.weight(1f))
                                }
                            }

                            if (isControlHeld) {
                                Column(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clip(RoundedCornerShape(16.dp))
                                        .background(c.accent.copy(alpha = 0.11f))
                                        .border(1.dp, c.accent.copy(alpha = 0.32f), RoundedCornerShape(16.dp))
                                        .padding(14.dp),
                                    verticalArrangement = Arrangement.spacedBy(8.dp),
                                ) {
                                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                        Box(modifier = Modifier.size(7.dp).clip(CircleShape).background(c.success))
                                        Text("你已接管 ${bot.name} 的电脑控制权", fontSize = 13.5.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)
                                    }
                                    Text("操作期间 Bot 会保持暂停等待；完成后点下方按钮将控制权交还给 Bot。", fontSize = 12.5.sp, color = c.secondaryInk)
                                    Box(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .grokLiquidInteractive(enabled = actionBusyLabel == null, freeDrag = false) {
                                                scope.launch { toggleTakeControl(take = false) }
                                            }
                                            .clip(RoundedCornerShape(12.dp))
                                            .background(c.accent)
                                            .padding(vertical = 10.dp),
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        Text("交还控制给 ${bot.name}", fontSize = 13.5.sp, fontWeight = FontWeight.SemiBold, color = Color.White)
                                    }
                                }
                            }

                            // 快捷操作栏
                            if (canCaptureLiveScreen) {
                                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    QuickActionChip(
                                        icon = Icons.Rounded.Refresh,
                                        label = "刷新",
                                        primary = false,
                                        enabled = !capturingFrame && actionBusyLabel == null,
                                        modifier = Modifier.weight(1f),
                                        onClick = { scope.launch { captureFrame(bot, vmMode = isVmReady, silent = false) } },
                                    )
                                    if (!isControlHeld) {
                                        QuickActionChip(
                                            icon = Icons.Rounded.PanTool,
                                            label = "接管控制",
                                            primary = true,
                                            enabled = actionBusyLabel == null,
                                            modifier = Modifier.weight(1f),
                                            onClick = { scope.launch { toggleTakeControl(take = true) } },
                                        )
                                    }
                                    if (isCloudReady || isVmReady) {
                                        QuickActionChip(
                                            icon = Icons.Rounded.OpenInNew,
                                            label = "远程桌面",
                                            primary = false,
                                            enabled = actionBusyLabel == null,
                                            modifier = Modifier.weight(1f),
                                            onClick = { scope.launch { openRemoteDesktop() } },
                                        )
                                    }
                                    if (isCloudReady && computerStatus?.teamComputer == null) {
                                        QuickActionChip(
                                            icon = Icons.Rounded.Bedtime,
                                            label = "休眠",
                                            primary = false,
                                            enabled = actionBusyLabel == null && !bot.isWorking,
                                            onClick = {
                                                scope.launch {
                                                    runCloudAction("sleep", "正在让云端桌面休眠…", "云端桌面已进入休眠", captureAfter = false)
                                                }
                                            },
                                        )
                                    } else if (isVmReady && localVmStatus?.mode == "per-bot") {
                                        QuickActionChip(
                                            icon = Icons.Rounded.Stop,
                                            label = "停止",
                                            primary = false,
                                            enabled = actionBusyLabel == null && !bot.isWorking,
                                            onClick = { scope.launch { runLocalVmLifecycle("stop", sharedMode = false) } },
                                        )
                                    }
                                }
                            } else if (isLocalSurface) {
                                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    QuickActionChip(
                                        icon = Icons.Rounded.Refresh,
                                        label = "刷新桌面",
                                        primary = false,
                                        enabled = !capturingFrame,
                                        modifier = Modifier.weight(1f),
                                        onClick = { scope.launch { captureHostScreenFrame(bot, silent = false) } },
                                    )
                                    QuickActionChip(
                                        icon = Icons.Rounded.Tune,
                                        label = if (hostScreenConnected) "投屏设置" else "配置投屏",
                                        primary = !hostScreenConnected,
                                        enabled = true,
                                        modifier = Modifier.weight(1f),
                                        onClick = {
                                            draftHostScreenUrl = store.hostScreenUrl
                                            draftHostScreenToken = store.hostScreenToken
                                            showHostBridgeConfig = true
                                        },
                                    )
                                    QuickActionChip(
                                        icon = Icons.Rounded.Language,
                                        label = "浏览器",
                                        primary = false,
                                        enabled = true,
                                        onClick = { activeTab = ComputerSheetTab.BROWSER },
                                    )
                                }
                            }

                            // 2. 「{Bot名} 的工作位置」3×2 六宫格
                            val localLabel = store.serverComputerConfig?.computerName?.trim()?.takeIf { it.isNotEmpty() } ?: "这台 Mac"
                            val choices = listOf(
                                ComputerPlaceOption("auto", null, "自动", null, Icons.Rounded.AutoAwesome),
                                ComputerPlaceOption(
                                    id = "cloud",
                                    mode = "cloud",
                                    title = "云端桌面",
                                    subtitle = if (cloudConfigured) (if (currentCloudBackend == "vps") "VPS" else "Boat") else "请先配置",
                                    icon = Icons.Rounded.Cloud,
                                ),
                                ComputerPlaceOption("vm", "vm", "私有桌面", null, Icons.Rounded.Inventory2),
                                ComputerPlaceOption("local", "local", localLabel, null, Icons.Rounded.DesktopWindows),
                                ComputerPlaceOption("browser", "browser", "浏览器", null, Icons.Rounded.Language),
                                ComputerPlaceOption("off", "off", "关闭", null, Icons.Rounded.PowerSettingsNew),
                            )

                            Column(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clip(RoundedCornerShape(16.dp))
                                    .background(c.cardSurface)
                                    .padding(14.dp),
                                verticalArrangement = Arrangement.spacedBy(12.dp),
                            ) {
                                Text("${bot.name} 的工作位置", fontSize = 15.5.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)

                                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                    for (rowChoices in choices.chunked(3)) {
                                        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                            for (choice in rowChoices) {
                                                val isSelected = (choice.mode == null && bot.computer.isNullOrEmpty()) ||
                                                    (choice.mode != null && bot.computer == choice.mode)
                                                Column(
                                                    modifier = Modifier
                                                        .weight(1f)
                                                        .heightIn(min = 72.dp)
                                                        .grokLiquidInteractive(enabled = actionBusyLabel == null, freeDrag = false, pressScale = 1.05f, maxStretch = 0.20f, maxShiftDp = 6f) {
                                                            if (isSelected) return@grokLiquidInteractive
                                                            if (choice.mode == "local" && bot.approvalMode == "auto") {
                                                                pendingLocalAutoConfirm = true
                                                            } else {
                                                                scope.launch { applyPlaceSelection(choice.mode, acknowledgeLocalAuto = false) }
                                                            }
                                                        }
                                                        .clip(RoundedCornerShape(12.dp))
                                                        .background(if (isSelected) c.accent.copy(alpha = 0.12f) else c.appBackground.copy(alpha = 0.65f))
                                                        .border(
                                                            width = if (isSelected) 1.3.dp else 0.7.dp,
                                                            color = if (isSelected) c.accent.copy(alpha = 0.7f) else c.hairline,
                                                            shape = RoundedCornerShape(12.dp),
                                                        )
                                                        .padding(horizontal = 6.dp, vertical = 9.dp),
                                                    horizontalAlignment = Alignment.CenterHorizontally,
                                                    verticalArrangement = Arrangement.Center,
                                                ) {
                                                    Icon(
                                                        imageVector = choice.icon,
                                                        contentDescription = null,
                                                        tint = if (isSelected) c.accent else c.secondaryInk,
                                                        modifier = Modifier.size(19.dp),
                                                    )
                                                    Spacer(modifier = Modifier.height(5.dp))
                                                    Text(
                                                        text = choice.title,
                                                        fontSize = 12.5.sp,
                                                        fontWeight = if (isSelected) FontWeight.SemiBold else FontWeight.Medium,
                                                        color = if (isSelected) c.primaryInk else c.secondaryInk,
                                                        maxLines = 1,
                                                        overflow = TextOverflow.Ellipsis,
                                                    )
                                                    if (!choice.subtitle.isNullOrEmpty()) {
                                                        Text(choice.subtitle, fontSize = 10.5.sp, color = c.tertiaryInk, maxLines = 1)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                Text(selectedPlaceDescription(bot, currentCloudBackend), fontSize = 12.5.sp, color = c.secondaryInk, lineHeight = 18.sp)

                                if (bot.computer == "cloud") {
                                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                        Text("云电脑服务源", fontSize = 12.sp, fontWeight = FontWeight.Medium, color = c.tertiaryInk)
                                        Row(
                                            modifier = Modifier
                                                .fillMaxWidth()
                                                .clip(CircleShape)
                                                .background(c.appBackground.copy(alpha = 0.7f))
                                                .padding(3.dp),
                                            horizontalArrangement = Arrangement.spacedBy(4.dp),
                                        ) {
                                            listOf("box" to "Boat 云端桌面", "vps" to "自建 VPS").forEach { (key, label) ->
                                                val sel = currentCloudBackend == key
                                                Box(
                                                    modifier = Modifier
                                                        .weight(1f)
                                                        .grokLiquidInteractive(enabled = actionBusyLabel == null && !bot.isWorking, freeDrag = false) {
                                                            if (!sel) scope.launch { switchCloudBackend(key) }
                                                        }
                                                        .clip(CircleShape)
                                                        .background(if (sel) c.accent else Color.Transparent)
                                                        .padding(vertical = 7.dp),
                                                    contentAlignment = Alignment.Center,
                                                ) {
                                                    Text(
                                                        text = label,
                                                        fontSize = 12.5.sp,
                                                        fontWeight = if (sel) FontWeight.SemiBold else FontWeight.Medium,
                                                        color = if (sel) Color.White else c.secondaryInk,
                                                    )
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // 2.5 「防抢鼠标 · Chrome / 浏览器驻留」双轨隔离卡片
                            ChromeHomeIsolationCard(
                                bot = bot,
                                store = store,
                                actionBusy = actionBusyLabel != null,
                                onOpenBrowserTab = { activeTab = ComputerSheetTab.BROWSER },
                                onOpenCreateSlot = {
                                    draftChromeSlotLabel = ""
                                    draftChromeSlotId = ""
                                    draftChromeSlotAutoBind = true
                                    showCreateChromeSlotDialog = true
                                },
                                onBindChromeHome = { mcpName, label ->
                                    scope.launch { bindBotToChromeHome(mcpName, label) }
                                },
                                onUnbindChromeHome = {
                                    scope.launch { unbindBotChromeHome() }
                                },
                                onBindNativeProfile = { profileId, displayName ->
                                    scope.launch { bindBotToNativeBrowserProfile(profileId, displayName) }
                                },
                            )

                            // 3. 「内置浏览器开关」卡片
                            val browserEnabled = bot.browser != false && (store.serverComputerConfig?.features?.browser != false)
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clip(RoundedCornerShape(16.dp))
                                    .background(c.cardSurface)
                                    .padding(horizontal = 14.dp, vertical = 10.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(12.dp),
                            ) {
                                Icon(Icons.Rounded.Language, contentDescription = null, tint = c.secondaryInk, modifier = Modifier.size(20.dp))
                                Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                    Text("${bot.name} 的内置浏览器", fontSize = 14.sp, fontWeight = FontWeight.Medium, color = c.primaryInk)
                                    Text(
                                        text = if (browserEnabled) "允许访问网页、阅读内容与辅助填表" else "已关闭该 Bot 的内置浏览器",
                                        fontSize = 12.sp,
                                        color = c.secondaryInk,
                                    )
                                }
                                Switch(
                                    checked = bot.browser != false,
                                    enabled = actionBusyLabel == null,
                                    onCheckedChange = { next -> scope.launch { toggleBrowser(next) } },
                                    colors = SwitchDefaults.colors(checkedThumbColor = Color.White, checkedTrackColor = c.accent),
                                )
                            }
                        } else {
                            Text(
                                text = "尚未加载到任何 Bot",
                                fontSize = 14.sp,
                                color = c.secondaryInk,
                                textAlign = TextAlign.Center,
                                modifier = Modifier.fillMaxWidth().padding(vertical = 56.dp),
                            )
                        }
                        Spacer(modifier = Modifier.height(10.dp))
                    }
                }

                ComputerSheetTab.BROWSER -> {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .verticalScroll(rememberScrollState())
                            .padding(horizontal = 16.dp, vertical = 4.dp),
                        verticalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        if (bot != null) {
                            // 顶部导航 + 地址栏
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                            ) {
                                Box(
                                    modifier = Modifier
                                        .size(34.dp)
                                        .alpha(if (browserControlling) 1f else 0.45f)
                                        .grokLiquidInteractive(enabled = browserControlling, freeDrag = false) {
                                            scope.launch { postBrowserSimpleAction("back") }
                                        }
                                        .clip(CircleShape)
                                        .background(c.cardSurface),
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Icon(Icons.Rounded.ArrowBack, contentDescription = "后退", tint = c.primaryInk, modifier = Modifier.size(17.dp))
                                }

                                Box(
                                    modifier = Modifier
                                        .size(34.dp)
                                        .alpha(if (browserControlling) 1f else 0.45f)
                                        .grokLiquidInteractive(enabled = browserControlling, freeDrag = false) {
                                            scope.launch { postBrowserSimpleAction("forward") }
                                        }
                                        .clip(CircleShape)
                                        .background(c.cardSurface),
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Icon(Icons.Rounded.ArrowForward, contentDescription = "前进", tint = c.primaryInk, modifier = Modifier.size(17.dp))
                                }

                                Box(
                                    modifier = Modifier
                                        .size(34.dp)
                                        .grokLiquidInteractive(freeDrag = false) {
                                            if (browserControlling) {
                                                scope.launch { postBrowserSimpleAction("reload") }
                                            } else {
                                                browserStreamNonce++
                                            }
                                        }
                                        .clip(CircleShape)
                                        .background(c.cardSurface),
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Icon(Icons.Rounded.Refresh, contentDescription = "刷新", tint = c.primaryInk, modifier = Modifier.size(17.dp))
                                }

                                Row(
                                    modifier = Modifier
                                        .weight(1f)
                                        .height(34.dp)
                                        .clip(CircleShape)
                                        .background(c.cardSurface)
                                        .padding(horizontal = 11.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                                ) {
                                    Icon(Icons.Rounded.Language, contentDescription = null, tint = c.tertiaryInk, modifier = Modifier.size(14.dp))
                                    BasicTextField(
                                        value = browserUrlText,
                                        onValueChange = { browserUrlText = it },
                                        enabled = browserControlling,
                                        singleLine = true,
                                        textStyle = TextStyle(color = c.primaryInk, fontSize = 13.sp),
                                        cursorBrush = SolidColor(c.accent),
                                        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Go),
                                        keyboardActions = KeyboardActions(
                                            onGo = {
                                                val raw = browserUrlText.trim()
                                                if (raw.isNotEmpty()) {
                                                    val target = if (raw.contains("://")) raw else "https://$raw"
                                                    val vid = browserViewerId
                                                    scope.launch {
                                                        postBrowserAction(
                                                            buildJsonObject {
                                                                put("type", "navigate")
                                                                put("url", target)
                                                                if (!vid.isNullOrEmpty()) put("viewerId", vid)
                                                            }
                                                        )
                                                    }
                                                }
                                            }
                                        ),
                                        modifier = Modifier.weight(1f),
                                        decorationBox = { inner ->
                                            if (browserUrlText.isEmpty()) {
                                                Text("输入网址回车跳转", fontSize = 13.sp, color = c.tertiaryInk)
                                            }
                                            inner()
                                        },
                                    )
                                }
                            }

                            // 实时可交互画框
                            val aspect = (browserDeviceWidth.toFloat() / browserDeviceHeight.coerceAtLeast(1).toFloat())
                                .coerceIn(1.2f, 2.0f)
                            Box(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .aspectRatio(aspect)
                                    .clip(RoundedCornerShape(16.dp))
                                    .background(c.cardSurface)
                                    .border(
                                        width = if (browserControlling) 1.6.dp else 0.7.dp,
                                        color = if (browserControlling) c.accent else c.hairline,
                                        shape = RoundedCornerShape(16.dp),
                                    )
                                    .onSizeChanged { browserBoxSize = it },
                                contentAlignment = Alignment.Center,
                            ) {
                                val bmp = browserBitmap
                                if (bmp != null) {
                                    Box(
                                        modifier = Modifier
                                            .fillMaxSize()
                                            .pointerInput(browserControlling, bmp, browserDeviceWidth, browserDeviceHeight, browserBoxSize) {
                                                detectTapGestures { offset ->
                                                    if (browserControlling) {
                                                        val boxW = browserBoxSize.width.toFloat().coerceAtLeast(1f)
                                                        val boxH = browserBoxSize.height.toFloat().coerceAtLeast(1f)
                                                        val imgAspect = bmp.width.toFloat() / bmp.height.coerceAtLeast(1).toFloat()
                                                        val boxAspect = boxW / boxH
                                                        val renderedW: Float
                                                        val renderedH: Float
                                                        if (imgAspect > boxAspect) {
                                                            renderedW = boxW
                                                            renderedH = boxW / imgAspect
                                                        } else {
                                                            renderedH = boxH
                                                            renderedW = boxH * imgAspect
                                                        }
                                                        val ox = (boxW - renderedW) * 0.5f
                                                        val oy = (boxH - renderedH) * 0.5f
                                                        val nx = ((offset.x - ox) / renderedW.coerceAtLeast(1f)).coerceIn(0f, 1f)
                                                        val ny = ((offset.y - oy) / renderedH.coerceAtLeast(1f)).coerceIn(0f, 1f)
                                                        val tx = (nx * browserDeviceWidth).roundToInt()
                                                        val ty = (ny * browserDeviceHeight).roundToInt()
                                                        haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                                        scope.launch { sendBrowserClick(tx, ty) }
                                                    } else {
                                                        fullscreenBitmap = bmp
                                                        fullscreenTitle = "${bot.name} 的浏览器"
                                                    }
                                                }
                                            },
                                    ) {
                                        Image(
                                            bitmap = bmp.asImageBitmap(),
                                            contentDescription = "${bot.name} 的浏览器",
                                            contentScale = ContentScale.Fit,
                                            modifier = Modifier.fillMaxSize(),
                                        )
                                        Row(
                                            modifier = Modifier
                                                .align(Alignment.TopStart)
                                                .padding(10.dp)
                                                .clip(CircleShape)
                                                .background(Color.Black.copy(alpha = 0.62f))
                                                .padding(horizontal = 9.dp, vertical = 4.5.dp),
                                            verticalAlignment = Alignment.CenterVertically,
                                            horizontalArrangement = Arrangement.spacedBy(5.dp),
                                        ) {
                                            Box(
                                                modifier = Modifier
                                                    .size(6.dp)
                                                    .clip(CircleShape)
                                                    .background(if (browserControlling) c.accent else c.success),
                                            )
                                            Text(
                                                text = if (browserControlling) "已接管 · 轻点画面即可点击" else "实时同步中",
                                                fontSize = 10.5.sp,
                                                fontWeight = FontWeight.Medium,
                                                color = Color.White,
                                            )
                                        }

                                        Row(
                                            modifier = Modifier
                                                .align(Alignment.TopEnd)
                                                .padding(10.dp)
                                                .grokLiquidInteractive(freeDrag = true, pressScale = 1.07f, maxStretch = 0.22f, maxShiftDp = 6f) {
                                                    fullscreenBitmap = bmp
                                                    fullscreenTitle = "${bot.name} 的浏览器"
                                                }
                                                .clip(CircleShape)
                                                .background(Color.Black.copy(alpha = 0.62f))
                                                .padding(horizontal = 9.dp, vertical = 5.dp),
                                            verticalAlignment = Alignment.CenterVertically,
                                            horizontalArrangement = Arrangement.spacedBy(4.dp),
                                        ) {
                                            Icon(Icons.Rounded.OpenInFull, contentDescription = null, tint = Color.White, modifier = Modifier.size(12.dp))
                                            Text("全屏", fontSize = 11.sp, fontWeight = FontWeight.Medium, color = Color.White)
                                        }
                                    }
                                } else {
                                    Column(
                                        modifier = Modifier.padding(16.dp),
                                        horizontalAlignment = Alignment.CenterHorizontally,
                                        verticalArrangement = Arrangement.spacedBy(9.dp),
                                    ) {
                                        if (browserConnecting || browserWaitingReason != null) {
                                            CircularProgressIndicator(strokeWidth = 2.dp, color = c.accent, modifier = Modifier.size(22.dp))
                                            Text(
                                                text = if (browserWaitingReason != null) "正在等待浏览器画面（$browserWaitingReason）…" else "正在连接 ${bot.name} 的实时浏览器画面…",
                                                fontSize = 13.sp,
                                                color = c.secondaryInk,
                                            )
                                        } else {
                                            Icon(Icons.Rounded.Language, contentDescription = null, tint = c.accent, modifier = Modifier.size(26.dp))
                                            Text(
                                                text = browserErrorText ?: "${bot.name} 尚未打开浏览器页面",
                                                fontSize = 13.5.sp,
                                                fontWeight = FontWeight.SemiBold,
                                                color = c.primaryInk,
                                                textAlign = TextAlign.Center,
                                            )
                                            Text(
                                                text = "当 Bot 浏览网页或点下方「接管浏览器控制」时，实时画面会自动呈现在这里。",
                                                fontSize = 12.sp,
                                                color = c.secondaryInk,
                                                textAlign = TextAlign.Center,
                                            )
                                            Row(
                                                modifier = Modifier
                                                    .grokLiquidInteractive(freeDrag = false) { browserStreamNonce++ }
                                                    .clip(CircleShape)
                                                    .background(c.accent)
                                                    .padding(horizontal = 14.dp, vertical = 8.dp),
                                                verticalAlignment = Alignment.CenterVertically,
                                                horizontalArrangement = Arrangement.spacedBy(5.dp),
                                            ) {
                                                Icon(Icons.Rounded.Refresh, contentDescription = null, tint = Color.White, modifier = Modifier.size(15.dp))
                                                Text("重新连接画面", fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold, color = Color.White)
                                            }
                                        }
                                    }
                                }
                            }

                            // 控制工具条
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                QuickActionChip(
                                    icon = Icons.Rounded.PanTool,
                                    label = if (browserControlling) "交还给 ${bot.name}" else "接管浏览器控制",
                                    primary = !browserControlling,
                                    enabled = browserViewerId != null,
                                    modifier = Modifier.weight(1f),
                                    onClick = {
                                        scope.launch {
                                            postBrowserSimpleAction(if (browserControlling) "release" else "take")
                                        }
                                    },
                                )
                                if (browserControlling) {
                                    QuickActionChip(
                                        icon = Icons.Rounded.Keyboard,
                                        label = "输入",
                                        primary = false,
                                        enabled = true,
                                        onClick = {
                                            browserTypeInput = ""
                                            showBrowserTypePrompt = true
                                        },
                                    )
                                    Box(
                                        modifier = Modifier
                                            .size(38.dp)
                                            .grokLiquidInteractive(freeDrag = false) { scope.launch { sendBrowserWheel(-360) } }
                                            .clip(RoundedCornerShape(12.dp))
                                            .background(c.cardSurface),
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        Icon(Icons.Rounded.ArrowUpward, contentDescription = "向上滚动", tint = c.primaryInk, modifier = Modifier.size(18.dp))
                                    }
                                    Box(
                                        modifier = Modifier
                                            .size(38.dp)
                                            .grokLiquidInteractive(freeDrag = false) { scope.launch { sendBrowserWheel(360) } }
                                            .clip(RoundedCornerShape(12.dp))
                                            .background(c.cardSurface),
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        Icon(Icons.Rounded.ArrowDownward, contentDescription = "向下滚动", tint = c.primaryInk, modifier = Modifier.size(18.dp))
                                    }
                                } else {
                                    QuickActionChip(
                                        icon = Icons.Rounded.RestartAlt,
                                        label = "重启",
                                        primary = false,
                                        enabled = true,
                                        onClick = { scope.launch { postBrowserSimpleAction("restart") } },
                                    )
                                }
                            }

                            if (browserHeld && !browserControlling) {
                                Text(
                                    text = "另一台设备正在接管此浏览器，点击「接管浏览器控制」可切换至本机。",
                                    fontSize = 12.sp,
                                    color = c.secondaryInk,
                                )
                            }
                        }
                        Spacer(modifier = Modifier.height(10.dp))
                    }
                }

                ComputerSheetTab.FLEET -> {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .verticalScroll(rememberScrollState())
                            .padding(horizontal = 16.dp, vertical = 4.dp),
                        verticalArrangement = Arrangement.spacedBy(14.dp),
                    ) {
                        if (loadingFleet && overviewRows.isEmpty()) {
                            Column(
                                modifier = Modifier.fillMaxWidth().padding(vertical = 56.dp),
                                horizontalAlignment = Alignment.CenterHorizontally,
                                verticalArrangement = Arrangement.spacedBy(10.dp),
                            ) {
                                CircularProgressIndicator(strokeWidth = 2.dp, color = c.accent, modifier = Modifier.size(24.dp))
                                Text("正在同步云电脑与 Bot 工作位置…", fontSize = 13.sp, color = c.secondaryInk)
                            }
                        } else {
                            FleetCardSection(title = "云端桌面（Boat）", icon = Icons.Rounded.Cloud) {
                                val boats = boatsPayload?.instances.orEmpty()
                                if (boats.isEmpty()) {
                                    Text(
                                        text = if (boatsPayload?.configured == true) {
                                            "暂无运行或已创建的云端桌面实例。"
                                        } else {
                                            "未配置 Boat 云端桌面（在电脑端设置配置后即可在这里统一开关与休眠）。"
                                        },
                                        fontSize = 13.sp,
                                        color = c.secondaryInk,
                                    )
                                } else {
                                    for (item in boats) {
                                        val running = item.state.lowercase() in setOf("running", "ready", "started", "active")
                                        Row(
                                            modifier = Modifier.fillMaxWidth().padding(vertical = 4.dp),
                                            verticalAlignment = Alignment.CenterVertically,
                                            horizontalArrangement = Arrangement.spacedBy(10.dp),
                                        ) {
                                            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                                Text(item.ownerName ?: item.name, fontSize = 14.5.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)
                                                Text("${item.name} · ${localizedMachineState(item.state)}", fontSize = 12.sp, color = c.secondaryInk)
                                            }
                                            if (running) {
                                                Text(
                                                    text = "休眠",
                                                    fontSize = 12.5.sp,
                                                    fontWeight = FontWeight.Medium,
                                                    color = c.primaryInk,
                                                    modifier = Modifier
                                                        .grokLiquidInteractive(enabled = item.inUse != true && actionBusyLabel == null, freeDrag = false) {
                                                            scope.launch {
                                                                actionBusyLabel = "正在休眠云端桌面…"
                                                                try {
                                                                    store.sleepManagedBoat(item.boxId)
                                                                    reloadFleetInventory()
                                                                } catch (e: Throwable) {
                                                                    errorMessage = e.localizedMessage
                                                                } finally {
                                                                    actionBusyLabel = null
                                                                }
                                                            }
                                                        }
                                                        .clip(CircleShape)
                                                        .background(c.raisedSurface)
                                                        .padding(horizontal = 11.dp, vertical = 5.5.dp),
                                                )
                                            }
                                        }
                                    }
                                }
                            }

                            val vpsList = vpsPayload?.instances.orEmpty()
                            if (vpsList.isNotEmpty()) {
                                FleetCardSection(title = "自建 VPS 云电脑", icon = Icons.Rounded.Dns) {
                                    for (item in vpsList) {
                                        Column(modifier = Modifier.fillMaxWidth().padding(vertical = 3.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                            Text(item.ownerName ?: item.name ?: item.containerName, fontSize = 14.5.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)
                                            val stText = if (item.running == true) "运行中" else localizedMachineState(item.state ?: "stopped")
                                            Text("${item.alias ?: "默认服务器"} · $stText", fontSize = 12.sp, color = c.secondaryInk)
                                        }
                                    }
                                }
                            }

                            val vmList = localVmInventory?.instances.orEmpty()
                            if (vmList.isNotEmpty()) {
                                FleetCardSection(title = "私有桌面（Local VM）", icon = Icons.Rounded.Inventory2) {
                                    for (item in vmList) {
                                        Column(modifier = Modifier.fillMaxWidth().padding(vertical = 3.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                            Text(item.botName ?: item.targetKey ?: "私有桌面", fontSize = 14.5.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)
                                            Text(if (item.ready == true) "就绪" else localizedMachineState(item.container ?: "stopped"), fontSize = 12.sp, color = c.secondaryInk)
                                        }
                                    }
                                }
                            }

                            val chromeSlotsOverview = store.chromeHomeServers
                            if (chromeSlotsOverview.isNotEmpty()) {
                                FleetCardSection(title = "真实 Chrome 资料驻留槽（零抢鼠标）", icon = Icons.Rounded.WebAsset) {
                                    for (srv in chromeSlotsOverview) {
                                        val residents = store.bots.filter { it.chromeHomeMcpName == srv.name }.map { it.name }
                                        val portStr = srv.chromeHomePort?.let { "127.0.0.1:$it" } ?: srv.name
                                        val resStr = if (residents.isEmpty()) "暂无住户" else "住户：${residents.joinToString("、")}"
                                        Row(
                                            modifier = Modifier.fillMaxWidth().padding(vertical = 3.dp),
                                            verticalAlignment = Alignment.CenterVertically,
                                            horizontalArrangement = Arrangement.spacedBy(10.dp),
                                        ) {
                                            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                                Text(srv.chromeHomeLabel, fontSize = 14.5.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)
                                                Text("$portStr · $resStr", fontSize = 12.sp, color = c.secondaryInk)
                                            }
                                            Text(
                                                text = "零抢鼠标",
                                                fontSize = 11.sp,
                                                fontWeight = FontWeight.SemiBold,
                                                color = c.success,
                                                modifier = Modifier
                                                    .clip(CircleShape)
                                                    .background(c.success.copy(alpha = 0.14f))
                                                    .padding(horizontal = 8.dp, vertical = 3.dp),
                                            )
                                        }
                                    }
                                }
                            }

                            if (store.localMacBotsCount > 1) {
                                Row(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clip(RoundedCornerShape(14.dp))
                                        .background(c.warning.copy(alpha = 0.11f))
                                        .padding(12.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                                ) {
                                    Icon(Icons.Rounded.Warning, contentDescription = null, tint = c.warning, modifier = Modifier.size(16.dp))
                                    Text(
                                        text = "当前有 ${store.localMacBotsCount} 个 Bot 同时共用这台 Mac 物理鼠标，点选下方网页型 Bot 可一键住进专属 Chrome 或内置浏览器。",
                                        fontSize = 12.sp,
                                        color = c.secondaryInk,
                                        lineHeight = 17.sp,
                                    )
                                }
                            }

                            FleetCardSection(title = "全部 Bot 工作位置（点选切换管理）", icon = Icons.Rounded.DesktopWindows) {
                                val rowByBot = remember(overviewRows) {
                                    val map = LinkedHashMap<String, BotComputerRow>()
                                    for (r in overviewRows) {
                                        if (r.threadId == null && !map.containsKey(r.botId)) {
                                            map[r.botId] = r
                                        }
                                    }
                                    map
                                }
                                for (b in store.bots) {
                                    val row = rowByBot[b.id]
                                    val placeLabel = store.computerPlaceShortLabel(b)
                                    val autoResolved = row?.autoKind?.let(::localizedKind)
                                    val stateLabel = row?.let { localizedMachineState(it.state) }
                                    val subtitle = if (autoResolved != null && b.computer.isNullOrEmpty() && !b.isUsingRealChromeHome) {
                                        "自动 → $autoResolved" + (stateLabel?.let { " · $it" }.orEmpty())
                                    } else {
                                        placeLabel + (stateLabel?.let { " · $it" }.orEmpty())
                                    }

                                    Row(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .grokLiquidInteractive(freeDrag = false, pressScale = 1.025f, maxStretch = 0.12f, maxShiftDp = 5f) {
                                                selectedBotId = b.id
                                                activeTab = ComputerSheetTab.SCREEN
                                            }
                                            .clip(RoundedCornerShape(10.dp))
                                            .padding(vertical = 6.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(11.dp),
                                    ) {
                                        BotMascotAvatar(bot = b, store = store, size = 32.dp, working = b.isWorking)
                                        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                            Text(b.name, fontSize = 14.5.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)
                                            Text(subtitle, fontSize = 12.sp, color = c.secondaryInk)
                                        }
                                        if (b.isIsolatedBrowserOnly) {
                                            Text(
                                                text = "零抢鼠标",
                                                fontSize = 10.5.sp,
                                                fontWeight = FontWeight.SemiBold,
                                                color = c.success,
                                                modifier = Modifier
                                                    .clip(CircleShape)
                                                    .background(c.success.copy(alpha = 0.14f))
                                                    .padding(horizontal = 7.dp, vertical = 2.5.dp),
                                            )
                                        }
                                        if (b.id == bot?.id) {
                                            Text(
                                                text = "当前",
                                                fontSize = 11.5.sp,
                                                fontWeight = FontWeight.SemiBold,
                                                color = c.accent,
                                                modifier = Modifier
                                                    .clip(CircleShape)
                                                    .background(c.accent.copy(alpha = 0.14f))
                                                    .padding(horizontal = 8.dp, vertical = 3.dp),
                                            )
                                        }
                                        Icon(Icons.Rounded.ChevronRight, contentDescription = null, tint = c.tertiaryInk, modifier = Modifier.size(18.dp))
                                    }
                                }
                            }
                        }
                        Spacer(modifier = Modifier.height(10.dp))
                    }
                }
            }
        }
    }

    // 确认切这台 Mac 弹窗
    if (pendingLocalAutoConfirm) {
        AlertDialog(
            onDismissRequest = { pendingLocalAutoConfirm = false },
            title = { Text("切换到「这台 Mac」确认") },
            text = { Text("当前 Bot 处于自动审批模式，切换到「这台 Mac」后它可以直接访问你电脑上的文件与应用。确认切换吗？") },
            confirmButton = {
                TextButton(
                    onClick = {
                        pendingLocalAutoConfirm = false
                        scope.launch { applyPlaceSelection("local", acknowledgeLocalAuto = true) }
                    }
                ) { Text("确认切换") }
            },
            dismissButton = {
                TextButton(onClick = { pendingLocalAutoConfirm = false }) { Text("取消") }
            },
        )
    }

    // Mac 桌面投屏伴侣配置弹窗
    if (showHostBridgeConfig) {
        AlertDialog(
            onDismissRequest = { showHostBridgeConfig = false },
            title = { Text("Mac 桌面实时投屏设置") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text(
                        text = "在 Mac 双击 scripts/start-mac-screen-bridge.command 开启只读投屏伴侣，把终端显示的口令粘贴到下方（同局域网地址留空会自动探测 :8801）。",
                        fontSize = 12.sp,
                        color = c.secondaryInk,
                    )
                    OutlinedTextField(
                        value = draftHostScreenUrl,
                        onValueChange = { draftHostScreenUrl = it },
                        label = { Text("投屏地址（可选）") },
                        placeholder = { Text("http://<Mac局域网地址>:8801") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth(),
                    )
                    OutlinedTextField(
                        value = draftHostScreenToken,
                        onValueChange = { draftHostScreenToken = it },
                        label = { Text("投屏口令（Bearer Token）") },
                        visualTransformation = PasswordVisualTransformation(),
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth(),
                    )
                    hostScreenLastError?.takeIf { it.isNotEmpty() }?.let { err ->
                        Text(err, fontSize = 12.sp, color = c.danger)
                    }
                }
            },
            confirmButton = {
                TextButton(
                    enabled = !testingHostScreen,
                    onClick = {
                        val targetBot = bot ?: return@TextButton
                        scope.launch {
                            testingHostScreen = true
                            store.saveHostScreenConfig(draftHostScreenUrl, draftHostScreenToken)
                            captureHostScreenFrame(targetBot, silent = false)
                            testingHostScreen = false
                            if (hostScreenConnected) {
                                showHostBridgeConfig = false
                            }
                        }
                    }
                ) {
                    Text(if (testingHostScreen) "连接中…" else "保存并连接")
                }
            },
            dismissButton = {
                TextButton(onClick = { showHostBridgeConfig = false }) { Text("取消") }
            },
        )
    }

    // 向浏览器输入文字弹窗
    if (showBrowserTypePrompt) {
        AlertDialog(
            onDismissRequest = { showBrowserTypePrompt = false },
            title = { Text("向浏览器输入文字") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    OutlinedTextField(
                        value = browserTypeInput,
                        onValueChange = { browserTypeInput = it },
                        label = { Text("要发送的文字") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth(),
                    )
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Checkbox(checked = browserTypePressEnter, onCheckedChange = { browserTypePressEnter = it })
                        Text("发送后自动按回车（Enter）", fontSize = 13.sp)
                    }
                }
            },
            confirmButton = {
                TextButton(
                    enabled = browserTypeInput.isNotEmpty() || browserTypePressEnter,
                    onClick = {
                        val text = browserTypeInput
                        val enter = browserTypePressEnter
                        showBrowserTypePrompt = false
                        scope.launch { sendBrowserTypedText(text, enter) }
                    }
                ) { Text("发送") }
            },
            dismissButton = {
                TextButton(onClick = { showBrowserTypePrompt = false }) { Text("取消") }
            },
        )
    }

    // 新建真实 Chrome 资料驻留槽弹窗
    if (showCreateChromeSlotDialog) {
        AlertDialog(
            onDismissRequest = { showCreateChromeSlotDialog = false },
            title = { Text("新建 Chrome 资料槽") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text(
                        text = "基于本机已初始化的伴侣模板新建一个独立可见 Chrome 资料槽，自动分配空闲 127.0.0.1 调试端口。",
                        fontSize = 12.sp,
                        color = c.secondaryInk,
                    )
                    OutlinedTextField(
                        value = draftChromeSlotLabel,
                        onValueChange = { draftChromeSlotLabel = it },
                        label = { Text("资料槽名称") },
                        placeholder = { Text("例如 研发 Chrome / 资料A") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth(),
                    )
                    OutlinedTextField(
                        value = draftChromeSlotId,
                        onValueChange = { draftChromeSlotId = it },
                        label = { Text("英文槽位 ID（可选）") },
                        placeholder = { Text("例如 work / research") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth(),
                    )
                    if (bot != null) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Checkbox(checked = draftChromeSlotAutoBind, onCheckedChange = { draftChromeSlotAutoBind = it })
                            Text("创建后让「${bot.name}」立即住进此槽并关闭鼠标", fontSize = 12.5.sp)
                        }
                    }
                }
            },
            confirmButton = {
                TextButton(
                    enabled = draftChromeSlotLabel.trim().isNotEmpty() && actionBusyLabel == null,
                    onClick = {
                        val label = draftChromeSlotLabel.trim()
                        val slotRaw = draftChromeSlotId.trim().ifEmpty { label }
                        val autoBind = draftChromeSlotAutoBind
                        showCreateChromeSlotDialog = false
                        scope.launch { createAndOptionallyBindChromeSlot(slotRaw, label, autoBind) }
                    },
                ) { Text("创建") }
            },
            dismissButton = {
                TextButton(onClick = { showCreateChromeSlotDialog = false }) { Text("取消") }
            },
        )
    }

    val fullBmp = fullscreenBitmap
    if (fullBmp != null) {
        FullscreenBitmapDialog(
            bitmap = fullBmp,
            title = fullscreenTitle.ifEmpty { "${bot?.name ?: "Bot"} 的屏幕" },
            onDismiss = { fullscreenBitmap = null },
        )
    }
}

@Composable
private fun ChromeHomeIsolationCard(
    bot: WireBot,
    store: AppStore,
    actionBusy: Boolean,
    onOpenBrowserTab: () -> Unit,
    onOpenCreateSlot: () -> Unit,
    onBindChromeHome: (String, String) -> Unit,
    onUnbindChromeHome: () -> Unit,
    onBindNativeProfile: (String?, String) -> Unit,
) {
    val c = LocalGrokColors.current
    val chromeSlots = store.chromeHomeServers
    val nativeProfiles = store.browserProfiles
    val isRealChromeIsolated = bot.isUsingRealChromeHome && bot.computer != "local"
    val isNativeBrowserIsolated = bot.computer == "browser"
    val isMouseCrowded = bot.computer == "local" && store.localMacBotsCount > 1

    val badgeTitle = when {
        isRealChromeIsolated -> "真实 Chrome · 零抢鼠标"
        isNativeBrowserIsolated -> "内置浏览器 · 零抢鼠标"
        isMouseCrowded -> "与 ${store.localMacBotsCount - 1} 个 Bot 共用鼠标"
        bot.computer == "local" -> "使用物理 Mac 鼠标"
        else -> "可按需隔离浏览器"
    }
    val badgeColor = when {
        isRealChromeIsolated -> c.success
        isNativeBrowserIsolated -> c.accent
        bot.computer == "local" -> c.warning
        else -> c.secondaryInk
    }

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(16.dp))
            .background(c.cardSurface)
            .padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Icon(
                imageVector = Icons.Rounded.Shield,
                contentDescription = null,
                tint = if (isRealChromeIsolated) c.success else c.accent,
                modifier = Modifier.size(16.dp),
            )
            Text(
                text = "防抢鼠标 · Chrome / 浏览器驻留",
                fontSize = 14.sp,
                fontWeight = FontWeight.SemiBold,
                color = c.primaryInk,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f),
            )
            Text(
                text = badgeTitle,
                fontSize = 11.sp,
                fontWeight = FontWeight.SemiBold,
                color = badgeColor,
                maxLines = 1,
                modifier = Modifier
                    .clip(CircleShape)
                    .background(badgeColor.copy(alpha = 0.14f))
                    .padding(horizontal = 8.dp, vertical = 3.5.dp),
            )
        }

        if (bot.isUsingRealChromeHome && bot.computer == "local") {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(12.dp))
                    .background(c.warning.copy(alpha = 0.11f))
                    .padding(10.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Icon(Icons.Rounded.Warning, contentDescription = null, tint = c.warning, modifier = Modifier.size(16.dp))
                Text(
                    text = "已绑定 Chrome 资料槽，但尚未关闭物理 Mac 鼠标，可能仍会抢鼠标。",
                    fontSize = 12.sp,
                    color = c.secondaryInk,
                    modifier = Modifier.weight(1f),
                )
                Text(
                    text = "关闭鼠标",
                    fontSize = 11.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = Color.White,
                    modifier = Modifier
                        .grokLiquidInteractive(enabled = !actionBusy, freeDrag = false) {
                            val boundName = bot.chromeHomeMcpName
                            if (boundName != null) {
                                onBindChromeHome(boundName, store.chromeHomeDisplayLabel(bot))
                            }
                        }
                        .clip(CircleShape)
                        .background(c.warning)
                        .padding(horizontal = 10.dp, vertical = 5.5.dp),
                )
            }
        } else if (isRealChromeIsolated) {
            val boundMcp = bot.chromeHomeMcpName
            val matched = chromeSlots.firstOrNull { it.name == boundMcp }
            val lbl = store.chromeHomeDisplayLabel(bot)
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(12.dp))
                    .background(c.success.copy(alpha = 0.10f))
                    .padding(10.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text("当前已住进「$lbl」", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)
                    Text(
                        text = if (matched?.chromeHomePort != null) {
                            "专属可见 Chrome 窗口 · 端口 :${matched.chromeHomePort} · 物理鼠标已禁用"
                        } else {
                            "专属真实 Chrome 窗口 · 物理鼠标已禁用"
                        },
                        fontSize = 11.5.sp,
                        color = c.secondaryInk,
                    )
                }
                Text(
                    text = "解除驻留",
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Medium,
                    color = c.primaryInk,
                    modifier = Modifier
                        .grokLiquidInteractive(enabled = !actionBusy, freeDrag = false, onClick = onUnbindChromeHome)
                        .clip(CircleShape)
                        .background(c.raisedSurface)
                        .padding(horizontal = 10.dp, vertical = 6.dp),
                )
            }
        }

        // 轨道二：真实 Chrome 资料驻留槽
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = "真实 Chrome 资料槽（独立窗口 · 零抢鼠标）",
                    fontSize = 12.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = c.secondaryInk,
                    modifier = Modifier.weight(1f),
                )
                if (store.chromeHomeTemplate != null) {
                    Row(
                        modifier = Modifier
                            .grokLiquidInteractive(enabled = !actionBusy, freeDrag = false, onClick = onOpenCreateSlot)
                            .clip(CircleShape)
                            .background(c.accent.copy(alpha = 0.14f))
                            .padding(horizontal = 9.dp, vertical = 4.5.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(3.dp),
                    ) {
                        Icon(Icons.Rounded.Add, contentDescription = null, tint = c.accent, modifier = Modifier.size(13.dp))
                        Text("新增槽位", fontSize = 11.5.sp, fontWeight = FontWeight.SemiBold, color = c.accent)
                    }
                }
            }

            if (chromeSlots.isEmpty()) {
                Text(
                    text = "在 Mac 上双击仓库中的 scripts/start-chrome-bot-homes.command 初始化首个真实 Chrome 资料槽后，即可在此一键把只需操控网页的 Bot 住进专属 Chrome 窗口，彻底不抢物理鼠标。",
                    fontSize = 12.sp,
                    color = c.tertiaryInk,
                    lineHeight = 17.sp,
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(12.dp))
                        .background(c.appBackground.copy(alpha = 0.55f))
                        .padding(10.dp),
                )
            } else {
                Column(verticalArrangement = Arrangement.spacedBy(7.dp)) {
                    for (srv in chromeSlots) {
                        val isCurrentSlot = bot.chromeHomeMcpName == srv.name
                        val residents = store.bots
                            .filter { it.chromeHomeMcpName == srv.name }
                            .map { it.name }
                        val portPart = srv.chromeHomePort?.let { ":$it" } ?: srv.chromeHomeSlot
                        val residentPart = if (residents.isEmpty()) "空闲" else "住户：${residents.joinToString("、")}"
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(12.dp))
                                .background(if (isCurrentSlot) c.success.copy(alpha = 0.08f) else c.appBackground.copy(alpha = 0.60f))
                                .border(
                                    width = if (isCurrentSlot) 1.2.dp else 0.7.dp,
                                    color = if (isCurrentSlot) c.success.copy(alpha = 0.45f) else c.hairline,
                                    shape = RoundedCornerShape(12.dp),
                                )
                                .padding(horizontal = 11.dp, vertical = 9.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(10.dp),
                        ) {
                            Icon(
                                imageVector = if (isCurrentSlot) Icons.Rounded.CheckCircle else Icons.Rounded.WebAsset,
                                contentDescription = null,
                                tint = if (isCurrentSlot) c.success else c.secondaryInk,
                                modifier = Modifier.size(18.dp),
                            )
                            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                Text(
                                    text = srv.chromeHomeLabel,
                                    fontSize = 13.5.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = c.primaryInk,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                                Text(
                                    text = "端口 $portPart · $residentPart",
                                    fontSize = 11.5.sp,
                                    color = c.secondaryInk,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            }
                            Text(
                                text = if (isCurrentSlot) "已住此槽" else "住进此槽",
                                fontSize = 12.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = if (isCurrentSlot) c.success else Color.White,
                                modifier = Modifier
                                    .grokLiquidInteractive(enabled = !actionBusy, freeDrag = false) {
                                        if (isCurrentSlot) {
                                            onUnbindChromeHome()
                                        } else {
                                            onBindChromeHome(srv.name, srv.chromeHomeLabel)
                                        }
                                    }
                                    .clip(CircleShape)
                                    .background(if (isCurrentSlot) c.success.copy(alpha = 0.16f) else c.accent)
                                    .padding(horizontal = 11.dp, vertical = 6.dp),
                            )
                        }
                    }
                }
            }
        }

        HorizontalDivider(color = c.hairline.copy(alpha = 0.6f))

        // 轨道一：原生内置多资料浏览器
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = "原生内置浏览器资料（手机可直接点屏）",
                    fontSize = 12.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = c.secondaryInk,
                    modifier = Modifier.weight(1f),
                )
                if (isNativeBrowserIsolated) {
                    Row(
                        modifier = Modifier
                            .grokLiquidInteractive(freeDrag = false, onClick = onOpenBrowserTab)
                            .clip(CircleShape)
                            .background(c.accent.copy(alpha = 0.14f))
                            .padding(horizontal = 9.dp, vertical = 4.5.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(3.dp),
                    ) {
                        Icon(Icons.Rounded.PlayArrow, contentDescription = null, tint = c.accent, modifier = Modifier.size(13.dp))
                        Text("去看屏", fontSize = 11.5.sp, fontWeight = FontWeight.SemiBold, color = c.accent)
                    }
                }
            }

            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                val isDefaultSelected = isNativeBrowserIsolated && bot.browserProfile.isNullOrEmpty()
                Row(
                    modifier = Modifier
                        .grokLiquidInteractive(enabled = !actionBusy, freeDrag = false) {
                            onBindNativeProfile(null, "默认独立槽")
                        }
                        .clip(CircleShape)
                        .background(if (isDefaultSelected) c.accent else c.appBackground.copy(alpha = 0.65f))
                        .border(
                            width = 0.7.dp,
                            color = if (isDefaultSelected) Color.Transparent else c.hairline,
                            shape = CircleShape,
                        )
                        .padding(horizontal = 11.dp, vertical = 7.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(5.dp),
                ) {
                    Icon(
                        imageVector = if (isDefaultSelected) Icons.Rounded.CheckCircle else Icons.Rounded.Language,
                        contentDescription = null,
                        tint = if (isDefaultSelected) Color.White else c.primaryInk,
                        modifier = Modifier.size(14.dp),
                    )
                    Text(
                        text = "默认独立槽",
                        fontSize = 12.5.sp,
                        fontWeight = if (isDefaultSelected) FontWeight.SemiBold else FontWeight.Medium,
                        color = if (isDefaultSelected) Color.White else c.primaryInk,
                    )
                }

                for (profile in nativeProfiles) {
                    val selected = isNativeBrowserIsolated && bot.browserProfile == profile.id
                    Row(
                        modifier = Modifier
                            .grokLiquidInteractive(enabled = !actionBusy, freeDrag = false) {
                                onBindNativeProfile(profile.id, profile.name)
                            }
                            .clip(CircleShape)
                            .background(if (selected) c.accent else c.appBackground.copy(alpha = 0.65f))
                            .border(
                                width = 0.7.dp,
                                color = if (selected) Color.Transparent else c.hairline,
                                shape = CircleShape,
                            )
                            .padding(horizontal = 11.dp, vertical = 7.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(5.dp),
                    ) {
                        Icon(
                            imageVector = if (selected) Icons.Rounded.CheckCircle else Icons.Rounded.Person,
                            contentDescription = null,
                            tint = if (selected) Color.White else c.primaryInk,
                            modifier = Modifier.size(14.dp),
                        )
                        Text(
                            text = profile.name,
                            fontSize = 12.5.sp,
                            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
                            color = if (selected) Color.White else c.primaryInk,
                        )
                    }
                }
            }

            if (nativeProfiles.isEmpty()) {
                Text(
                    text = "提示：点「默认独立槽」即可立即切入内置浏览器防抢鼠标；如需多个原生命名资料，可在 Mac 向导新建后刷新。",
                    fontSize = 11.5.sp,
                    color = c.tertiaryInk,
                    lineHeight = 16.sp,
                )
            }
        }
    }
}

@Composable
private fun ScreenPlaceholderBody(
    bot: WireBot,
    resolvedSurface: String,
    currentCloudBackend: String,
    chromeHomeLabel: String,
    computerStatus: BotComputerStatus?,
    localVmStatus: LocalVmStatus?,
    loadingStatus: Boolean,
    actionBusyLabel: String?,
    canCaptureLiveScreen: Boolean,
    capturingFrame: Boolean,
    hostScreenError: String?,
    onOpenHostConfig: () -> Unit,
    onOpenBrowserTab: () -> Unit,
    onProvisionCloud: () -> Unit,
    onLocalVmAction: (String, Boolean) -> Unit,
) {
    val c = LocalGrokColors.current
    Column(
        modifier = Modifier.padding(14.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        when {
            loadingStatus || actionBusyLabel != null || (canCaptureLiveScreen && capturingFrame) -> {
                CircularProgressIndicator(strokeWidth = 2.dp, color = c.accent, modifier = Modifier.size(22.dp))
                Text(
                    text = actionBusyLabel ?: if (canCaptureLiveScreen) "正在获取实时画面…" else "正在检查电脑状态…",
                    fontSize = 13.sp,
                    color = c.secondaryInk,
                )
            }

            resolvedSurface == "local" -> {
                Icon(Icons.Rounded.DesktopWindows, contentDescription = null, tint = c.accent, modifier = Modifier.size(26.dp))
                Text("当前正在使用你这台 Mac", fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)
                Text(
                    text = hostScreenError ?: "在 Mac 双击启动只读桌面投屏伴侣后，即可在手机实时观看这台 Mac 的屏幕。",
                    fontSize = 11.5.sp,
                    color = c.secondaryInk,
                    textAlign = TextAlign.Center,
                    maxLines = 3,
                    overflow = TextOverflow.Ellipsis,
                )
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Row(
                        modifier = Modifier
                            .grokLiquidInteractive(freeDrag = false, onClick = onOpenHostConfig)
                            .clip(CircleShape)
                            .background(c.accent)
                            .padding(horizontal = 12.dp, vertical = 7.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(5.dp),
                    ) {
                        Icon(Icons.Rounded.Tune, contentDescription = null, tint = Color.White, modifier = Modifier.size(14.dp))
                        Text("配置 Mac 投屏", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = Color.White)
                    }
                    Row(
                        modifier = Modifier
                            .grokLiquidInteractive(freeDrag = false, onClick = onOpenBrowserTab)
                            .clip(CircleShape)
                            .background(c.raisedSurface)
                            .padding(horizontal = 12.dp, vertical = 7.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(5.dp),
                    ) {
                        Icon(Icons.Rounded.Language, contentDescription = null, tint = c.primaryInk, modifier = Modifier.size(14.dp))
                        Text("看内置浏览器", fontSize = 12.sp, fontWeight = FontWeight.Medium, color = c.primaryInk)
                    }
                }
            }

            resolvedSurface == "cloud" -> {
                val stateStr = (computerStatus?.box?.state ?: computerStatus?.container ?: computerStatus?.state).orEmpty().lowercase()
                val isTeam = computerStatus?.teamComputer != null
                if (computerStatus?.configured == false && !isTeam) {
                    Icon(Icons.Rounded.Cloud, contentDescription = null, tint = c.tertiaryInk, modifier = Modifier.size(28.dp))
                    Text(
                        text = if (currentCloudBackend == "vps") "尚未配置自建 VPS" else "尚未配置 Boat 云端桌面",
                        fontSize = 14.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = c.primaryInk,
                    )
                    Text(
                        text = if (currentCloudBackend == "vps") {
                            "请先在电脑端设置里填写 VPS SSH 别名，或下方切换为其他工作位置。"
                        } else {
                            "请先在电脑端设置里配置 Boat 密钥，或切换为自建 VPS / 这台 Mac。"
                        },
                        fontSize = 12.sp,
                        color = c.secondaryInk,
                        textAlign = TextAlign.Center,
                    )
                } else {
                    val isAsleep = stateStr in setOf("archived", "stopped", "sleeping", "paused")
                    Icon(
                        imageVector = if (isAsleep) Icons.Rounded.Bedtime else Icons.Rounded.Cloud,
                        contentDescription = null,
                        tint = c.accent,
                        modifier = Modifier.size(28.dp),
                    )
                    Text(
                        text = if (isAsleep) "云端桌面正在休眠" else (computerStatus?.problem ?: "云端桌面尚未启动"),
                        fontSize = 14.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = c.primaryInk,
                        textAlign = TextAlign.Center,
                    )
                    if (!isTeam) {
                        Row(
                            modifier = Modifier
                                .grokLiquidInteractive(enabled = actionBusyLabel == null && !bot.isWorking, freeDrag = false, onClick = onProvisionCloud)
                                .clip(CircleShape)
                                .background(c.accent)
                                .padding(horizontal = 14.dp, vertical = 8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(5.dp),
                        ) {
                            Icon(Icons.Rounded.PlayArrow, contentDescription = null, tint = Color.White, modifier = Modifier.size(16.dp))
                            Text(if (isAsleep) "唤醒云端桌面" else "启动云端桌面", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = Color.White)
                        }
                    }
                }
            }

            resolvedSurface == "vm" -> {
                val container = localVmStatus?.container ?: "missing"
                Icon(Icons.Rounded.Inventory2, contentDescription = null, tint = c.secondaryInk, modifier = Modifier.size(28.dp))
                Text(
                    text = if (container == "stopped") "私有桌面已停止" else (localVmStatus?.problem ?: "私有桌面未运行"),
                    fontSize = 14.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = c.primaryInk,
                    textAlign = TextAlign.Center,
                )
                val canStart = container == "stopped" ||
                    (localVmStatus?.mode == "per-bot" && localVmStatus.image == true && localVmStatus.create_supported == true)
                if (canStart) {
                    val action = if (container == "stopped") "start" else "run"
                    val sharedMode = localVmStatus?.mode != "per-bot"
                    Row(
                        modifier = Modifier
                            .grokLiquidInteractive(enabled = actionBusyLabel == null && !bot.isWorking, freeDrag = false) {
                                onLocalVmAction(action, sharedMode)
                            }
                            .clip(CircleShape)
                            .background(c.accent)
                            .padding(horizontal = 14.dp, vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(5.dp),
                    ) {
                        Icon(Icons.Rounded.PlayArrow, contentDescription = null, tint = Color.White, modifier = Modifier.size(16.dp))
                        Text(if (container == "stopped") "启动私有桌面" else "创建私有桌面", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = Color.White)
                    }
                }
            }

            resolvedSurface == "browser" -> {
                Icon(Icons.Rounded.Language, contentDescription = null, tint = c.accent, modifier = Modifier.size(26.dp))
                Text("当前正在使用内置浏览器", fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)
                Text(
                    text = "${bot.name} 正在专属浏览器中浏览网页，可切到实时画面观看或接管操作。",
                    fontSize = 11.5.sp,
                    color = c.secondaryInk,
                    textAlign = TextAlign.Center,
                )
                Row(
                    modifier = Modifier
                        .grokLiquidInteractive(freeDrag = false, onClick = onOpenBrowserTab)
                        .clip(CircleShape)
                        .background(c.accent)
                        .padding(horizontal = 14.dp, vertical = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(5.dp),
                ) {
                    Icon(Icons.Rounded.PlayArrow, contentDescription = null, tint = Color.White, modifier = Modifier.size(16.dp))
                    Text("查看实时浏览器画面", fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold, color = Color.White)
                }
            }

            resolvedSurface == "off" && bot.isUsingRealChromeHome -> {
                Icon(Icons.Rounded.VerifiedUser, contentDescription = null, tint = c.success, modifier = Modifier.size(28.dp))
                Text(
                    text = "已住进专属 Chrome「${chromeHomeLabel.ifEmpty { "已绑定" }}」",
                    fontSize = 14.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = c.primaryInk,
                    textAlign = TextAlign.Center,
                )
                Text(
                    text = "物理鼠标控制已自动关闭，${bot.name} 仅通过 CDP 操控该独立 Chrome 资料窗口，完全不会影响其他用 Mac 鼠标的 Bot。",
                    fontSize = 11.5.sp,
                    color = c.secondaryInk,
                    textAlign = TextAlign.Center,
                )
            }

            resolvedSurface == "off" -> {
                Icon(Icons.Rounded.PowerSettingsNew, contentDescription = null, tint = c.tertiaryInk, modifier = Modifier.size(28.dp))
                Text("已关闭电脑与浏览器", fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)
                Text(
                    text = "在下方选择「这台 Mac」「云端桌面」或「私有桌面」即可重新启用。",
                    fontSize = 12.sp,
                    color = c.secondaryInk,
                    textAlign = TextAlign.Center,
                )
            }

            else -> {
                Icon(Icons.Rounded.AutoAwesome, contentDescription = null, tint = c.secondaryInk, modifier = Modifier.size(26.dp))
                Text("自动分配工作位置", fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)
                Text(
                    text = "发消息后服务端会自动选择内置浏览器、这台 Mac 或云端桌面；也可直看内置浏览器实时画面。",
                    fontSize = 11.5.sp,
                    color = c.secondaryInk,
                    textAlign = TextAlign.Center,
                )
                Row(
                    modifier = Modifier
                        .grokLiquidInteractive(freeDrag = false, onClick = onOpenBrowserTab)
                        .clip(CircleShape)
                        .background(c.raisedSurface)
                        .padding(horizontal = 13.dp, vertical = 7.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(5.dp),
                ) {
                    Icon(Icons.Rounded.Language, contentDescription = null, tint = c.primaryInk, modifier = Modifier.size(14.dp))
                    Text("打开实时浏览器画面", fontSize = 12.sp, fontWeight = FontWeight.Medium, color = c.primaryInk)
                }
            }
        }
    }
}

@Composable
private fun QuickActionChip(
    icon: ImageVector,
    label: String,
    primary: Boolean,
    enabled: Boolean,
    modifier: Modifier = Modifier,
    onClick: () -> Unit,
) {
    val c = LocalGrokColors.current
    Row(
        modifier = modifier
            .alpha(if (enabled) 1f else 0.45f)
            .grokLiquidInteractive(enabled = enabled, freeDrag = false, onClick = onClick)
            .clip(RoundedCornerShape(12.dp))
            .background(if (primary) c.accent else c.cardSurface)
            .padding(horizontal = 10.dp, vertical = 9.5.dp),
        horizontalArrangement = Arrangement.Center,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(
            imageVector = icon,
            contentDescription = null,
            tint = if (primary) Color.White else c.primaryInk,
            modifier = Modifier.size(15.dp),
        )
        Spacer(modifier = Modifier.size(4.dp))
        Text(
            text = label,
            fontSize = 12.5.sp,
            fontWeight = if (primary) FontWeight.SemiBold else FontWeight.Medium,
            color = if (primary) Color.White else c.primaryInk,
            maxLines = 1,
        )
    }
}

@Composable
private fun FleetCardSection(
    title: String,
    icon: ImageVector,
    content: @Composable () -> Unit,
) {
    val c = LocalGrokColors.current
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Icon(icon, contentDescription = null, tint = c.accent, modifier = Modifier.size(16.dp))
            Text(title, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)
        }
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(16.dp))
                .background(c.cardSurface)
                .padding(14.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            content()
        }
    }
}

@Composable
fun FullscreenBitmapDialog(
    bitmap: Bitmap,
    title: String,
    onDismiss: () -> Unit,
) {
    var scale by remember { mutableFloatStateOf(1f) }
    val transformState = rememberTransformableState { zoomChange, _, _ ->
        scale = (scale * zoomChange).coerceIn(1f, 4f)
    }

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false),
    ) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(Color.Black),
        ) {
            Image(
                bitmap = bitmap.asImageBitmap(),
                contentDescription = title,
                contentScale = ContentScale.Fit,
                modifier = Modifier
                    .fillMaxSize()
                    .graphicsLayer(scaleX = scale, scaleY = scale)
                    .transformable(state = transformState),
            )
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .statusBarsPadding()
                    .padding(horizontal = 16.dp, vertical = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = title,
                    fontSize = 15.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = Color.White,
                    modifier = Modifier.weight(1f),
                )
                Box(
                    modifier = Modifier
                        .size(36.dp)
                        .grokLiquidInteractive(freeDrag = true, onClick = onDismiss)
                        .clip(CircleShape)
                        .background(Color.White.copy(alpha = 0.18f)),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(Icons.Rounded.Close, contentDescription = "关闭", tint = Color.White, modifier = Modifier.size(20.dp))
                }
            }
        }
    }
}

private fun surfaceBadgeText(surface: String, cloudBackend: String): String = when (surface) {
    "local" -> "这台电脑"
    "cloud" -> if (cloudBackend == "vps") "自建 VPS" else "云端桌面"
    "vm" -> "私有桌面"
    "browser" -> "内置浏览器"
    "off" -> "已关闭"
    else -> "自动"
}

private fun selectedPlaceDescription(bot: WireBot, cloudBackend: String): String = when (bot.computer) {
    null, "" -> "按任务需要，自动使用内置浏览器、这台电脑上的私有桌面或这台电脑的屏幕。"
    "cloud" -> if (cloudBackend == "vps") {
        "${bot.name} 会在你配置的自建 VPS 容器桌面中独立工作，不占用本机屏幕。"
    } else {
        "${bot.name} 会在专属的 Boat 云端桌面中独立工作，不占用你本机的键鼠和屏幕。"
    }
    "vm" -> "${bot.name} 会在你电脑本地的隔离容器私有桌面中运行，保护宿主机环境。"
    "local" -> "${bot.name} 可以在这里使用你的文件和应用程序；开启 Mac 桌面投屏伴侣后即可在手机实时观看。"
    "browser" -> "${bot.name} 只使用自带的专属浏览器读取网页和填写表单。"
    "off" -> "已关闭电脑和浏览器工具，${bot.name} 仅进行纯对话与已授权接口操作。"
    else -> "${bot.name} 可以在这里使用你的文件和应用程序。"
}

private fun localizedKind(kind: String): String = when (kind) {
    "local" -> "这台 Mac"
    "cloud" -> "云端桌面"
    "vps" -> "自建 VPS"
    "vm" -> "私有桌面"
    "browser" -> "浏览器"
    "off" -> "关闭"
    else -> "自动"
}

private fun localizedMachineState(state: String): String = when (state.lowercase()) {
    "ready", "running", "active", "started" -> "就绪"
    "starting", "booting", "creating" -> "启动中"
    "asleep", "archived", "stopped", "sleeping", "paused" -> "休眠中"
    "none", "missing" -> "未创建"
    "unreachable", "error", "failed" -> "不可达"
    else -> "未知"
}
