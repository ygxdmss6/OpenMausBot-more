package dev.openmausbot.android.ui.sheets

import android.content.Intent
import android.net.Uri
import androidx.browser.customtabs.CustomTabsIntent
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Extension
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.openmausbot.android.core.models.ToolkitCard
import dev.openmausbot.android.state.AppStore
import dev.openmausbot.android.ui.components.AuthenticatedImage
import dev.openmausbot.android.ui.theme.LocalGrokColors
import dev.openmausbot.android.ui.theme.grokFloatingGlass
import dev.openmausbot.android.ui.theme.grokLiquidInteractive
import kotlinx.coroutines.launch

/**
 * 1:1 复刻左下角「连接应用」原生页面：
 * 顶栏关闭 + 标题 + 已连接 N 个；横向分类胶囊；为你推荐 + 精选插件 + MCP 服务器；底部悬浮搜索栏；
 * 点击「连接」拉起 Chrome Custom Tabs 完成 OAuth 授权，已连接可点击断开。
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ConnectedAppsSheet(
    store: AppStore,
    onDismiss: () -> Unit,
) {
    val c = LocalGrokColors.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)

    var selectedCategory by remember { mutableStateOf("all") }
    var searchQuery by remember { mutableStateOf("") }
    var busySlug by remember { mutableStateOf<String?>(null) }
    var errorMsg by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(Unit) {
        store.loadConnectors(fresh = true)
    }

    val categories = remember {
        listOf(
            "all" to "全部",
            "productivity" to "效率",
            "communication" to "通信",
            "developer" to "开发",
            "design" to "设计与媒体",
            "mcp" to "MCP 服务",
        )
    }

    val q = searchQuery.trim()
    val filteredCatalog = remember(store.connectorCatalog, selectedCategory, q) {
        store.connectorCatalog.filter { card ->
            val matchCat = when (selectedCategory) {
                "all" -> true
                "mcp" -> false
                else -> card.categories.orEmpty().any { it.contains(selectedCategory, ignoreCase = true) }
            }
            val matchQ = q.isEmpty() ||
                card.label.contains(q, ignoreCase = true) ||
                card.blurb.contains(q, ignoreCase = true) ||
                card.slug.contains(q, ignoreCase = true)
            matchCat && matchQ
        }
    }

    val filteredSuggestions = remember(store.connectorSuggestions, selectedCategory, q) {
        if (selectedCategory != "all" || q.isNotEmpty()) emptyList()
        else store.connectorSuggestions.filter { store.connectorStates[it.slug]?.connected != true }
    }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = c.appBackground,
        dragHandle = null,
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(640.dp)
                .navigationBarsPadding()
                .imePadding(),
        ) {
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(horizontal = 18.dp, vertical = 14.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                // 顶栏
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Box(
                        modifier = Modifier
                            .size(38.dp)
                            .grokLiquidInteractive(freeDrag = true, pressScale = 1.09f, maxStretch = 0.30f, maxShiftDp = 11f, onClick = onDismiss)
                            .grokFloatingGlass(CircleShape, elevation = 5.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Icon(Icons.Rounded.Close, contentDescription = "关闭", tint = c.primaryInk, modifier = Modifier.size(18.dp))
                    }
                    Spacer(modifier = Modifier.weight(1f))
                    Text("连接应用", fontSize = 17.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)
                    Spacer(modifier = Modifier.weight(1f))
                    Text(
                        text = "已连接 ${store.connectedAppsCount} 个",
                        fontSize = 13.sp,
                        fontWeight = FontWeight.Medium,
                        color = c.primaryInk,
                        modifier = Modifier
                            .grokLiquidInteractive(freeDrag = true, pressScale = 1.08f, maxStretch = 0.28f, maxShiftDp = 10f) {
                                scope.launch { store.loadConnectors(fresh = true) }
                            }
                            .grokFloatingGlass(CircleShape, elevation = 5.dp)
                            .padding(horizontal = 12.dp, vertical = 7.dp),
                    )
                }

                // 分类标签条
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .horizontalScroll(rememberScrollState()),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    for ((id, label) in categories) {
                        val sel = id == selectedCategory
                        Text(
                            text = label,
                            fontSize = 13.5.sp,
                            fontWeight = if (sel) FontWeight.SemiBold else FontWeight.Medium,
                            color = if (sel) (if (c.isDark) Color(0xFF111318) else Color.White) else c.primaryInk,
                            modifier = Modifier
                                .grokLiquidInteractive(freeDrag = false, pressScale = 1.07f, maxStretch = 0.24f) {
                                    selectedCategory = id
                                }
                                .clip(CircleShape)
                                .background(if (sel) (if (c.isDark) Color.White else Color(0xFF111318)) else c.cardSurface)
                                .padding(horizontal = 14.dp, vertical = 7.dp),
                        )
                    }
                }

                if (!errorMsg.isNullOrEmpty()) {
                    Text(errorMsg!!, fontSize = 13.sp, color = c.danger)
                }

                if (store.loadingConnectors && store.connectorCatalog.isEmpty() && store.mcpServers.isEmpty()) {
                    Box(modifier = Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.Center) {
                        CircularProgressIndicator(strokeWidth = 2.5.dp, color = c.accent)
                    }
                } else {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .weight(1f)
                            .verticalScroll(rememberScrollState()),
                        verticalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        if (filteredSuggestions.isNotEmpty()) {
                            Text("为你推荐", fontSize = 15.5.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)
                            for (card in filteredSuggestions) {
                                ConnectorAppRow(
                                    store = store,
                                    card = card,
                                    connected = store.connectorStates[card.slug]?.connected == true,
                                    busy = busySlug == card.slug,
                                    onAction = {
                                        busySlug = card.slug
                                        errorMsg = null
                                        scope.launch {
                                            try {
                                                val authUrl = store.startAuthorizeConnector(card.slug)
                                                if (!authUrl.isNullOrEmpty()) {
                                                    val uri = Uri.parse(authUrl)
                                                    runCatching {
                                                        CustomTabsIntent.Builder().build().launchUrl(context, uri)
                                                    }.onFailure {
                                                        context.startActivity(Intent(Intent.ACTION_VIEW, uri))
                                                    }
                                                }
                                            } catch (e: Throwable) {
                                                errorMsg = e.localizedMessage
                                            } finally {
                                                busySlug = null
                                            }
                                        }
                                    },
                                )
                            }
                        }

                        if (selectedCategory != "mcp" && filteredCatalog.isNotEmpty()) {
                            Text("精选插件", fontSize = 15.5.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)
                            for (card in filteredCatalog) {
                                val connected = store.connectorStates[card.slug]?.connected == true
                                ConnectorAppRow(
                                    store = store,
                                    card = card,
                                    connected = connected,
                                    busy = busySlug == card.slug,
                                    onAction = {
                                        busySlug = card.slug
                                        errorMsg = null
                                        scope.launch {
                                            try {
                                                if (connected) {
                                                    val accId = store.connectorStates[card.slug]?.accounts?.firstOrNull()?.id
                                                    store.disconnectConnector(card.slug, accId)
                                                } else {
                                                    val authUrl = store.startAuthorizeConnector(card.slug)
                                                    if (!authUrl.isNullOrEmpty()) {
                                                        val uri = Uri.parse(authUrl)
                                                        runCatching {
                                                            CustomTabsIntent.Builder().build().launchUrl(context, uri)
                                                        }.onFailure {
                                                            context.startActivity(Intent(Intent.ACTION_VIEW, uri))
                                                        }
                                                    }
                                                }
                                            } catch (e: Throwable) {
                                                errorMsg = e.localizedMessage
                                            } finally {
                                                busySlug = null
                                            }
                                        }
                                    },
                                )
                            }
                        }

                        if ((selectedCategory == "all" || selectedCategory == "mcp") && store.mcpServers.isNotEmpty()) {
                            Text("MCP 服务器", fontSize = 15.5.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)
                            for (srv in store.mcpServers) {
                                val ok = srv.connected == true || srv.status.equals("connected", ignoreCase = true)
                                Row(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clip(RoundedCornerShape(14.dp))
                                        .background(c.cardSurface)
                                        .padding(12.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                                ) {
                                    Box(
                                        modifier = Modifier
                                            .size(40.dp)
                                            .clip(RoundedCornerShape(10.dp))
                                            .background(c.raisedSurface),
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        Icon(Icons.Rounded.Extension, contentDescription = null, tint = c.primaryInk, modifier = Modifier.size(20.dp))
                                    }
                                    Column(modifier = Modifier.weight(1f)) {
                                        Text(srv.name, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)
                                        Text(
                                            text = srv.url ?: srv.command ?: "本地 MCP 服务",
                                            fontSize = 12.5.sp,
                                            color = c.secondaryInk,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis,
                                        )
                                    }
                                    Text(
                                        text = if (ok) "已连接" else "未连接",
                                        fontSize = 12.5.sp,
                                        fontWeight = FontWeight.Medium,
                                        color = if (ok) c.success else c.secondaryInk,
                                        modifier = Modifier
                                            .clip(CircleShape)
                                            .background(if (ok) c.success.copy(alpha = 0.14f) else c.raisedSurface)
                                            .padding(horizontal = 10.dp, vertical = 5.dp),
                                    )
                                }
                            }
                        }

                        Spacer(modifier = Modifier.height(68.dp))
                    }
                }
            }

            // 底部悬浮搜索栏
            Row(
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .fillMaxWidth()
                    .padding(horizontal = 18.dp, vertical = 12.dp)
                    .height(48.dp)
                    .grokFloatingGlass(CircleShape, elevation = 8.dp)
                    .padding(horizontal = 16.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Icon(Icons.Rounded.Search, contentDescription = null, tint = c.secondaryInk, modifier = Modifier.size(18.dp))
                Box(modifier = Modifier.weight(1f)) {
                    if (searchQuery.isEmpty()) Text("搜索应用和技能", fontSize = 15.sp, color = c.secondaryInk)
                    BasicTextField(
                        value = searchQuery,
                        onValueChange = { searchQuery = it },
                        singleLine = true,
                        textStyle = TextStyle(color = c.primaryInk, fontSize = 15.sp),
                        cursorBrush = SolidColor(c.accent),
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
                if (searchQuery.isNotEmpty()) {
                    Icon(
                        imageVector = Icons.Rounded.Close,
                        contentDescription = "清空",
                        tint = c.tertiaryInk,
                        modifier = Modifier
                            .size(21.dp)
                            .grokLiquidInteractive(freeDrag = true, pressScale = 1.12f, maxStretch = 0.26f) {
                                searchQuery = ""
                            }
                            .padding(2.dp),
                    )
                }
            }
        }
    }
}

@Composable
private fun ConnectorAppRow(
    store: AppStore,
    card: ToolkitCard,
    connected: Boolean,
    busy: Boolean,
    onAction: () -> Unit,
) {
    val c = LocalGrokColors.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        if (!card.logo.isNullOrEmpty()) {
            AuthenticatedImage(
                store = store,
                path = card.logo,
                modifier = Modifier
                    .size(42.dp)
                    .clip(RoundedCornerShape(10.dp))
                    .background(c.cardSurface),
                placeholder = {
                    Icon(Icons.Rounded.Extension, contentDescription = null, tint = c.secondaryInk, modifier = Modifier.size(20.dp))
                },
            )
        } else {
            Box(
                modifier = Modifier
                    .size(42.dp)
                    .clip(RoundedCornerShape(10.dp))
                    .background(c.cardSurface),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = card.label.take(1).uppercase(),
                    fontSize = 17.sp,
                    fontWeight = FontWeight.Bold,
                    color = c.primaryInk,
                )
            }
        }

        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(card.label, fontSize = 15.5.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (card.blurb.isNotEmpty()) {
                Text(card.blurb, fontSize = 13.sp, color = c.secondaryInk, maxLines = 2, overflow = TextOverflow.Ellipsis, lineHeight = 17.5.sp)
            }
        }

        Box(
            modifier = Modifier
                .grokLiquidInteractive(enabled = !busy, freeDrag = false, pressScale = 1.08f, maxStretch = 0.26f, onClick = onAction)
                .clip(CircleShape)
                .background(if (connected) c.cardSurface else c.raisedSurface)
                .padding(horizontal = 14.dp, vertical = 7.dp),
            contentAlignment = Alignment.Center,
        ) {
            if (busy) {
                CircularProgressIndicator(strokeWidth = 2.dp, color = c.primaryInk, modifier = Modifier.size(15.dp))
            } else {
                Text(
                    text = if (connected) "已连接" else "连接",
                    fontSize = 13.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = if (connected) c.secondaryInk else c.primaryInk,
                )
            }
        }
    }
}
