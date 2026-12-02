package dev.openmausbot.android.ui.screens

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Forum
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.Star
import androidx.compose.material.icons.rounded.Warning
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.openmausbot.android.core.models.WireBot
import dev.openmausbot.android.core.models.WireGroup
import dev.openmausbot.android.core.text.AttachmentMarkup
import dev.openmausbot.android.state.AppStore
import dev.openmausbot.android.state.ChatTarget
import dev.openmausbot.android.state.ConnectionState
import dev.openmausbot.android.ui.components.BotMascotAvatar
import dev.openmausbot.android.ui.components.RoomAvatar
import dev.openmausbot.android.ui.theme.LocalGrokColors
import dev.openmausbot.android.ui.theme.grokFloatingGlass
import dev.openmausbot.android.ui.theme.grokLiquidInteractive
import kotlinx.coroutines.launch
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

private sealed interface FeedItem {
    val id: String
    val target: ChatTarget
    val lastAt: Double
    val isUnread: Boolean
    val isWorking: Boolean

    data class GroupItem(val group: WireGroup, override val lastAt: Double) : FeedItem {
        override val id: String get() = "group:${group.id}"
        override val target: ChatTarget get() = ChatTarget.Group(group.id)
        override val isUnread: Boolean get() = group.unread
        override val isWorking: Boolean get() = group.isCurrentlyWorking
    }

    data class BotItem(val bot: WireBot, override val lastAt: Double) : FeedItem {
        override val id: String get() = "bot:${bot.id}"
        override val target: ChatTarget get() = ChatTarget.Bot(bot.id)
        override val isUnread: Boolean get() = bot.unread
        override val isWorking: Boolean get() = bot.isWorking
    }
}

/**
 * 1:1 复刻极简纯原生主页面：
 * 顶部左右液态毛玻璃圆钮 + 96dp 居中置顶主角 Bot 橙金星标 + 统一时间混排对话流
 * + 悬浮蓝色未读跳转胶囊 + 左下角三方格带加号关联应用键 + 右侧胶囊搜索栏。
 */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalFoundationApi::class)
@Composable
fun ConversationListScreen(
    store: AppStore,
    onOpenChat: (ChatTarget) -> Unit,
    onOpenSettings: () -> Unit,
    onOpenCreateBot: () -> Unit,
    onOpenNewGroup: () -> Unit,
    onOpenConnectedApps: () -> Unit,
    onOpenRoomSettings: (String) -> Unit,
    onOpenBotModel: (String) -> Unit,
    onOpenBotComputer: (String) -> Unit,
) {
    val c = LocalGrokColors.current
    val haptic = LocalHapticFeedback.current
    val scope = rememberCoroutineScope()
    val listState = rememberLazyListState()

    var searchText by remember { mutableStateOf("") }
    var refreshing by remember { mutableStateOf(false) }
    var showPlusMenu by remember { mutableStateOf(false) }

    LaunchedEffect(store.isPaired) {
        if (store.isPaired && store.connectorCatalog.isEmpty()) {
            store.loadConnectors()
        }
    }

    val trimmedSearch = searchText.trim()
    val heroBot = store.heroBot
    val botMap = remember(store.bots) { store.bots.associateBy { it.id } }

    val feedItems = remember(store.groups, store.bots, store.messagesByThread, trimmedSearch, heroBot) {
        val items = mutableListOf<FeedItem>()
        for (g in store.groups) {
            if (g.dm == true) continue
            if (trimmedSearch.isNotEmpty()) {
                val matchName = g.name.contains(trimmedSearch, ignoreCase = true)
                val matchMember = g.memberIds.mapNotNull { botMap[it] }
                    .any { it.name.contains(trimmedSearch, ignoreCase = true) }
                if (!matchName && !matchMember) continue
            }
            items.add(FeedItem.GroupItem(g, store.lastActivityTimestamp(ChatTarget.Group(g.id))))
        }
        for (b in store.bots) {
            if (trimmedSearch.isEmpty() && b.id == heroBot?.id) continue
            if (trimmedSearch.isNotEmpty()) {
                val matchName = b.name.contains(trimmedSearch, ignoreCase = true)
                val matchTitle = b.title?.contains(trimmedSearch, ignoreCase = true) == true
                if (!matchName && !matchTitle) continue
            }
            items.add(FeedItem.BotItem(b, store.lastActivityTimestamp(ChatTarget.Bot(b.id))))
        }
        items.sortedWith(
            compareByDescending<FeedItem> { it.lastAt }
                .thenByDescending { it.isWorking }
                .thenBy { it.id }
        )
    }

    val unreadItems = remember(feedItems) { feedItems.filter { it.isUnread } }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(c.appBackground),
    ) {
        PullToRefreshBox(
            isRefreshing = refreshing,
            onRefresh = {
                scope.launch {
                    refreshing = true
                    runCatching { store.refreshSnapshot() }
                    refreshing = false
                }
            },
            modifier = Modifier.fillMaxSize(),
        ) {
            LazyColumn(
                state = listState,
                modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(top = 0.dp, bottom = 0.dp),
            ) {
                item(key = "top-spacer") {
                    Spacer(
                        modifier = Modifier
                            .statusBarsPadding()
                            .height(60.dp),
                    )
                }

                store.bannerError?.let { banner ->
                    item(key = "error-banner") {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = 18.dp, vertical = 6.dp)
                                .clip(RoundedCornerShape(14.dp))
                                .background(c.cardSurface)
                                .padding(horizontal = 14.dp, vertical = 10.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(10.dp),
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.Warning,
                                contentDescription = null,
                                tint = c.warning,
                                modifier = Modifier.size(18.dp),
                            )
                            Text(
                                text = banner,
                                fontSize = 13.sp,
                                color = c.primaryInk,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.weight(1f),
                            )
                            Text(
                                text = "关闭",
                                fontSize = 12.5.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = c.accent,
                                modifier = Modifier
                                    .grokLiquidInteractive(freeDrag = false) { store.bannerError = null }
                                    .padding(horizontal = 4.dp, vertical = 2.dp),
                            )
                        }
                    }
                }

                // 居中置顶主角 Bot 展示区
                if (trimmedSearch.isEmpty() && heroBot != null) {
                    item(key = "hero-bot") {
                        HeroBotSection(
                            bot = heroBot,
                            store = store,
                            onClick = {
                                haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                onOpenChat(ChatTarget.Bot(heroBot.id))
                            },
                            onOpenModel = { onOpenBotModel(heroBot.id) },
                            onOpenComputer = { onOpenBotComputer(heroBot.id) },
                            onMarkRead = { scope.launch { store.markRead(ChatTarget.Bot(heroBot.id)) } },
                        )
                    }
                }

                if (feedItems.isEmpty() && (heroBot == null || trimmedSearch.isNotEmpty())) {
                    item(key = "empty-feed") {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(top = 56.dp, start = 28.dp, end = 28.dp),
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.spacedBy(10.dp),
                        ) {
                            Icon(
                                imageVector = if (trimmedSearch.isEmpty()) Icons.Rounded.Forum else Icons.Rounded.Search,
                                contentDescription = null,
                                tint = c.tertiaryInk,
                                modifier = Modifier.size(34.dp),
                            )
                            Text(
                                text = if (trimmedSearch.isEmpty()) {
                                    "还没有对话，点右上角 + 创建你的第一个 Bot"
                                } else {
                                    "没有找到匹配「$trimmedSearch」的对话"
                                },
                                fontSize = 14.5.sp,
                                color = c.secondaryInk,
                            )
                        }
                    }
                } else {
                    items(feedItems, key = { it.id }) { item ->
                        FeedRowItem(
                            item = item,
                            store = store,
                            botMap = botMap,
                            onClick = {
                                haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                onOpenChat(item.target)
                            },
                            onOpenRoomSettings = onOpenRoomSettings,
                            onOpenBotModel = onOpenBotModel,
                            onOpenBotComputer = onOpenBotComputer,
                            onSetHero = { botId -> scope.launch { store.setHeroBot(botId) } },
                            onMarkRead = { target -> scope.launch { store.markRead(target) } },
                        )
                    }
                }

                item(key = "bottom-spacer") {
                    Spacer(
                        modifier = Modifier
                            .navigationBarsPadding()
                            .height(126.dp),
                    )
                }
            }
        }

        // 顶部液态毛玻璃左右圆钮（带柔和顶部渐隐）
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .align(Alignment.TopCenter)
                .background(
                    Brush.verticalGradient(
                        colors = listOf(
                            c.appBackground.copy(alpha = 0.94f),
                            c.appBackground.copy(alpha = 0.58f),
                            Color.Transparent,
                        )
                    )
                )
                .statusBarsPadding()
                .padding(horizontal = 18.dp, vertical = 8.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                // 左上：服务器状态与外观设置圆钮（液态玻璃随指拉成椭圆）
                Box(
                    modifier = Modifier
                        .size(44.dp)
                        .grokLiquidInteractive(freeDrag = true, pressScale = 1.09f, maxStretch = 0.32f, maxShiftDp = 12f) {
                            onOpenSettings()
                        }
                        .grokFloatingGlass(CircleShape),
                    contentAlignment = Alignment.Center,
                ) {
                    Box(
                        modifier = Modifier
                            .size(34.dp)
                            .clip(CircleShape)
                            .background(if (c.isDark) Color.White.copy(alpha = 0.14f) else Color(0xFFE6E7EB)),
                    )
                    if (store.connectionState !is ConnectionState.Connected) {
                        val dotColor = when (store.connectionState) {
                            is ConnectionState.Connected -> c.success
                            is ConnectionState.Connecting, is ConnectionState.Reconnecting -> c.warning
                            is ConnectionState.Disconnected -> c.danger
                        }
                        Box(
                            modifier = Modifier
                                .offset(x = 12.dp, y = 12.dp)
                                .size(9.dp)
                                .clip(CircleShape)
                                .background(dotColor)
                                .border(1.5.dp, c.appBackground, CircleShape),
                        )
                    }
                }

                Spacer(modifier = Modifier.weight(1f))

                // 右上：创建新 Bot 圆钮（支持 360° 液态拉扯，静止长按弹出建群菜单）
                Box {
                    Box(
                        modifier = Modifier
                            .size(44.dp)
                            .grokLiquidInteractive(
                                freeDrag = true,
                                pressScale = 1.09f,
                                maxStretch = 0.32f,
                                maxShiftDp = 12f,
                                onLongClick = { showPlusMenu = true },
                                onClick = { onOpenCreateBot() },
                            )
                            .grokFloatingGlass(CircleShape),
                        contentAlignment = Alignment.Center,
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.Add,
                            contentDescription = "创建新 Bot",
                            tint = c.primaryInk,
                            modifier = Modifier.size(23.dp),
                        )
                    }
                    DropdownMenu(
                        expanded = showPlusMenu,
                        onDismissRequest = { showPlusMenu = false },
                    ) {
                        DropdownMenuItem(
                            text = { Text("创建新 Bot") },
                            onClick = {
                                showPlusMenu = false
                                onOpenCreateBot()
                            },
                        )
                        DropdownMenuItem(
                            text = { Text("新建群聊") },
                            onClick = {
                                showPlusMenu = false
                                onOpenNewGroup()
                            },
                        )
                    }
                }
            }
        }

        // 底部悬浮未读胶囊 + 左下角关联应用键 + 右侧胶囊搜索栏
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .align(Alignment.BottomCenter)
                .background(
                    Brush.verticalGradient(
                        colors = listOf(
                            Color.Transparent,
                            c.appBackground.copy(alpha = 0.88f),
                            c.appBackground,
                        )
                    )
                )
                .navigationBarsPadding()
                .imePadding()
                .padding(horizontal = 16.dp, vertical = 10.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            AnimatedVisibility(
                visible = unreadItems.isNotEmpty() && trimmedSearch.isEmpty(),
                enter = scaleIn() + fadeIn(),
                exit = scaleOut() + fadeOut(),
            ) {
                Row(
                    modifier = Modifier
                        .grokLiquidInteractive(freeDrag = true, pressScale = 1.08f, maxStretch = 0.28f, maxShiftDp = 11f) {
                            val firstUnread = unreadItems.firstOrNull() ?: return@grokLiquidInteractive
                            val idx = feedItems.indexOfFirst { it.id == firstUnread.id }
                            if (idx >= 0) {
                                scope.launch {
                                    // +2 补偿顶部占位与主角 Bot item
                                    listState.animateScrollToItem((idx + 2).coerceAtLeast(0))
                                }
                            }
                        }
                        .shadow(10.dp, CircleShape, ambientColor = c.accent.copy(alpha = 0.35f), spotColor = c.accent.copy(alpha = 0.35f))
                        .clip(CircleShape)
                        .background(c.accent)
                        .padding(horizontal = 16.dp, vertical = 9.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    Text(
                        text = "${unreadItems.count()} 个未读",
                        fontSize = 14.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = Color.White,
                    )
                    Icon(
                        imageVector = Icons.Rounded.KeyboardArrowDown,
                        contentDescription = null,
                        tint = Color.White,
                        modifier = Modifier.size(16.dp),
                    )
                }
            }

            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                // 左下角：关联应用按钮（三方格 + 右下角加号，液态随指拉成椭圆）
                Box(
                    modifier = Modifier
                        .size(50.dp)
                        .grokLiquidInteractive(freeDrag = true, pressScale = 1.09f, maxStretch = 0.32f, maxShiftDp = 12f) {
                            onOpenConnectedApps()
                        }
                        .grokFloatingGlass(CircleShape, elevation = 10.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    AppsGridPlusIcon(
                        tint = c.primaryInk,
                        modifier = Modifier.size(21.dp),
                    )
                }

                // 右侧：圆角胶囊搜索栏
                Row(
                    modifier = Modifier
                        .weight(1f)
                        .height(50.dp)
                        .grokFloatingGlass(CircleShape, elevation = 10.dp)
                        .padding(horizontal = 16.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Search,
                        contentDescription = null,
                        tint = c.secondaryInk,
                        modifier = Modifier.size(19.dp),
                    )
                    Box(modifier = Modifier.weight(1f), contentAlignment = Alignment.CenterStart) {
                        if (searchText.isEmpty()) {
                            Text(
                                text = "搜索",
                                fontSize = 16.sp,
                                color = c.secondaryInk,
                            )
                        }
                        BasicTextField(
                            value = searchText,
                            onValueChange = { searchText = it },
                            singleLine = true,
                            textStyle = TextStyle(color = c.primaryInk, fontSize = 16.sp),
                            cursorBrush = SolidColor(c.accent),
                            modifier = Modifier.fillMaxWidth(),
                        )
                    }
                    if (searchText.isNotEmpty()) {
                        Icon(
                            imageVector = Icons.Rounded.Close,
                            contentDescription = "清空搜索",
                            tint = c.tertiaryInk,
                            modifier = Modifier
                                .size(22.dp)
                                .grokLiquidInteractive(freeDrag = true, pressScale = 1.12f, maxStretch = 0.26f) {
                                    searchText = ""
                                }
                                .padding(2.dp),
                        )
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun HeroBotSection(
    bot: WireBot,
    store: AppStore,
    onClick: () -> Unit,
    onOpenModel: () -> Unit,
    onOpenComputer: () -> Unit,
    onMarkRead: () -> Unit,
) {
    val c = LocalGrokColors.current
    val haptic = LocalHapticFeedback.current
    var showMenu by remember { mutableStateOf(false) }

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .grokLiquidInteractive(
                freeDrag = false,
                pressScale = 1.045f,
                maxStretch = 0.16f,
                maxShiftDp = 6f,
                onLongClick = { showMenu = true },
                onClick = onClick,
            )
            .padding(top = 6.dp, bottom = 22.dp),
        contentAlignment = Alignment.Center,
    ) {
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Box(contentAlignment = Alignment.BottomEnd) {
                BotMascotAvatar(
                    bot = bot,
                    store = store,
                    size = 96.dp,
                    working = bot.isWorking,
                )
                Box(
                    modifier = Modifier
                        .offset(x = 2.dp, y = 2.dp)
                        .size(29.dp)
                        .clip(CircleShape)
                        .background(c.starGold)
                        .border(2.6.dp, c.appBackground, CircleShape),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Star,
                        contentDescription = null,
                        tint = Color.White,
                        modifier = Modifier.size(16.dp),
                    )
                }
            }

            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Text(
                    text = bot.name,
                    fontSize = 15.sp,
                    fontWeight = FontWeight.Medium,
                    color = c.primaryInk,
                )
                if (bot.unread) {
                    Box(
                        modifier = Modifier
                            .size(8.dp)
                            .clip(CircleShape)
                            .background(c.accent),
                    )
                }
            }
        }

        DropdownMenu(
            expanded = showMenu,
            onDismissRequest = { showMenu = false },
        ) {
            if (bot.unread) {
                DropdownMenuItem(
                    text = { Text("标为已读") },
                    onClick = {
                        showMenu = false
                        onMarkRead()
                    },
                )
            }
            DropdownMenuItem(
                text = { Text("切换模型与速度") },
                onClick = {
                    showMenu = false
                    onOpenModel()
                },
            )
            DropdownMenuItem(
                text = { Text("屏幕与云电脑") },
                onClick = {
                    showMenu = false
                    onOpenComputer()
                },
            )
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun FeedRowItem(
    item: FeedItem,
    store: AppStore,
    botMap: Map<String, WireBot>,
    onClick: () -> Unit,
    onOpenRoomSettings: (String) -> Unit,
    onOpenBotModel: (String) -> Unit,
    onOpenBotComputer: (String) -> Unit,
    onSetHero: (String) -> Unit,
    onMarkRead: (ChatTarget) -> Unit,
) {
    val c = LocalGrokColors.current
    val haptic = LocalHapticFeedback.current
    var showMenu by remember { mutableStateOf(false) }

    Box {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .grokLiquidInteractive(
                    freeDrag = false,
                    pressScale = 1.02f,
                    maxStretch = 0.10f,
                    maxShiftDp = 4f,
                    onLongClick = { showMenu = true },
                    onClick = onClick,
                )
                .padding(horizontal = 20.dp, vertical = 11.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            when (item) {
                is FeedItem.GroupItem -> {
                    val members = remember(item.group.memberIds, botMap) {
                        item.group.memberIds.mapNotNull { botMap[it] }
                    }
                    RoomAvatar(
                        group = item.group,
                        members = members,
                        store = store,
                        size = 50.dp,
                        working = item.group.isCurrentlyWorking,
                    )
                    Column(
                        modifier = Modifier.weight(1f),
                        verticalArrangement = Arrangement.spacedBy(4.dp),
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text(
                                text = item.group.name,
                                fontSize = 16.5.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = c.primaryInk,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.weight(1f, fill = false),
                            )
                            if (item.group.unread) {
                                Spacer(modifier = Modifier.width(6.dp))
                                Box(
                                    modifier = Modifier
                                        .size(8.dp)
                                        .clip(CircleShape)
                                        .background(c.accent),
                                )
                            }
                            Spacer(modifier = Modifier.weight(1f))
                            if (item.lastAt > 0) {
                                Spacer(modifier = Modifier.width(6.dp))
                                Text(
                                    text = formatRelativeZhDate(item.lastAt),
                                    fontSize = 13.sp,
                                    color = c.tertiaryInk,
                                )
                            }
                        }
                        Text(
                            text = groupSubtitle(item.group, members, store),
                            fontSize = 14.5.sp,
                            color = if (item.group.isCurrentlyWorking) c.accent else c.secondaryInk,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }

                is FeedItem.BotItem -> {
                    BotMascotAvatar(
                        bot = item.bot,
                        store = store,
                        size = 50.dp,
                        working = item.bot.isWorking,
                    )
                    Column(
                        modifier = Modifier.weight(1f),
                        verticalArrangement = Arrangement.spacedBy(4.dp),
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text(
                                text = item.bot.name,
                                fontSize = 16.5.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = c.primaryInk,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.weight(1f, fill = false),
                            )
                            if (item.bot.unread) {
                                Spacer(modifier = Modifier.width(6.dp))
                                Box(
                                    modifier = Modifier
                                        .size(8.dp)
                                        .clip(CircleShape)
                                        .background(c.accent),
                                )
                            }
                            Spacer(modifier = Modifier.weight(1f))
                            if (item.lastAt > 0) {
                                Spacer(modifier = Modifier.width(6.dp))
                                Text(
                                    text = formatRelativeZhDate(item.lastAt),
                                    fontSize = 13.sp,
                                    color = c.tertiaryInk,
                                )
                            }
                        }
                        Text(
                            text = botSubtitle(item.bot, store),
                            fontSize = 14.5.sp,
                            color = if (item.bot.isWorking) c.accent else c.secondaryInk,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
            }
        }

        DropdownMenu(
            expanded = showMenu,
            onDismissRequest = { showMenu = false },
        ) {
            if (item.isUnread) {
                DropdownMenuItem(
                    text = { Text("标为已读") },
                    onClick = {
                        showMenu = false
                        onMarkRead(item.target)
                    },
                )
            }
            when (item) {
                is FeedItem.GroupItem -> {
                    DropdownMenuItem(
                        text = { Text("群聊设置") },
                        onClick = {
                            showMenu = false
                            onOpenRoomSettings(item.group.id)
                        },
                    )
                }
                is FeedItem.BotItem -> {
                    DropdownMenuItem(
                        text = { Text("切换模型与速度") },
                        onClick = {
                            showMenu = false
                            onOpenBotModel(item.bot.id)
                        },
                    )
                    DropdownMenuItem(
                        text = { Text("屏幕与云电脑") },
                        onClick = {
                            showMenu = false
                            onOpenBotComputer(item.bot.id)
                        },
                    )
                    DropdownMenuItem(
                        text = { Text("设为置顶主角") },
                        onClick = {
                            showMenu = false
                            onSetHero(item.bot.id)
                        },
                    )
                }
            }
        }
    }
}

/** 左下角关联应用专属矢量图标（3 个圆角小方块 + 右下角加号，1:1 复刻设计）。 */
@Composable
private fun AppsGridPlusIcon(tint: Color, modifier: Modifier = Modifier) {
    Canvas(modifier = modifier) {
        val s = size.minDimension
        val box = s * 0.39f
        val gap = s * 0.14f
        val stroke = (s * 0.09f).coerceAtLeast(3.2f)
        val radius = CornerRadius(box * 0.28f, box * 0.28f)
        val total = box * 2 + gap
        val ox = (s - total) / 2f
        val oy = (s - total) / 2f

        val rects = listOf(
            Offset(ox, oy),
            Offset(ox + box + gap, oy),
            Offset(ox, oy + box + gap),
        )
        for (tl in rects) {
            drawRoundRect(
                color = tint,
                topLeft = tl,
                size = Size(box, box),
                cornerRadius = radius,
                style = Stroke(width = stroke),
            )
        }
        val pcx = ox + box + gap + box / 2f
        val pcy = oy + box + gap + box / 2f
        val half = box * 0.44f
        drawLine(tint, Offset(pcx - half, pcy), Offset(pcx + half, pcy), strokeWidth = stroke, cap = StrokeCap.Round)
        drawLine(tint, Offset(pcx, pcy - half), Offset(pcx, pcy + half), strokeWidth = stroke, cap = StrokeCap.Round)
    }
}

private fun groupSubtitle(group: WireGroup, members: List<WireBot>, store: AppStore): String {
    val activeIds = group.activeThreadSpeakerIds
    if (activeIds.size >= 2) {
        val names = activeIds.take(2).mapNotNull { id -> members.firstOrNull { it.id == id }?.name }
        return if (activeIds.size == 2) {
            "${names.joinToString("、")} 正在并发工作…"
        } else {
            "${names.joinToString("、")} 等 ${activeIds.size} 个成员正在并发工作…"
        }
    }
    activeIds.firstOrNull()?.let { id ->
        members.firstOrNull { it.id == id }?.let { return "${it.name} 正在工作…" }
    }
    if (group.isCurrentlyWorking) return "团队正在工作…"
    val last = store.messagesByThread[group.threadId]?.lastOrNull { it.kind == "text" && !it.text.isNullOrEmpty() }
    if (last != null) {
        val clean = AttachmentMarkup.split(last.text.orEmpty()).displayText.replace('\n', ' ').trim()
        val sender = last.from?.name
        return if (!sender.isNullOrEmpty()) "@$sender $clean" else clean
    }
    return "${members.size} 位成员"
}

private fun botSubtitle(bot: WireBot, store: AppStore): String {
    if (bot.isWaitingOnYou) return "等待你的确认…"
    if (bot.isWorking) return "正在思考…"
    val last = store.messagesByThread[bot.threadId]?.lastOrNull { it.kind == "text" && !it.text.isNullOrEmpty() }
    if (last != null) {
        val clean = AttachmentMarkup.split(last.text.orEmpty()).displayText.replace('\n', ' ').trim()
        if (clean.isNotEmpty()) return clean
    }
    return bot.title?.takeIf { it.isNotBlank() } ?: "点击开始对话"
}

private fun formatRelativeZhDate(epochMs: Double): String {
    val millis = if (epochMs > 10_000_000_000.0) epochMs.toLong() else (epochMs * 1000.0).toLong()
    val date = Date(millis)
    val now = Calendar.getInstance()
    val target = Calendar.getInstance().apply { time = date }

    val sameYear = now.get(Calendar.YEAR) == target.get(Calendar.YEAR)
    val dayDiff = now.get(Calendar.DAY_OF_YEAR) - target.get(Calendar.DAY_OF_YEAR)
    return when {
        sameYear && dayDiff == 0 -> SimpleDateFormat("HH:mm", Locale.CHINA).format(date)
        sameYear && dayDiff == 1 -> "昨天"
        sameYear && dayDiff in 2..6 -> SimpleDateFormat("EEEE", Locale.CHINA).format(date)
        else -> SimpleDateFormat("M/d", Locale.CHINA).format(date)
    }
}
