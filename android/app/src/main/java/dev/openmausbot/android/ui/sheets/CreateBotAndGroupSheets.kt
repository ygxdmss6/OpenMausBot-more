package dev.openmausbot.android.ui.sheets

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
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
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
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
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.openmausbot.android.core.models.GroupDefaultResponder
import dev.openmausbot.android.core.models.WireBot
import dev.openmausbot.android.core.models.WireGroup
import dev.openmausbot.android.state.AppStore
import dev.openmausbot.android.ui.components.BotMascotAvatar
import dev.openmausbot.android.ui.components.BotMascotPreview
import dev.openmausbot.android.ui.components.BotPaletteSwatch
import dev.openmausbot.android.ui.components.MascotSilhouette
import dev.openmausbot.android.ui.theme.LocalGrokColors
import dev.openmausbot.android.ui.theme.grokFloatingGlass
import dev.openmausbot.android.ui.theme.grokLiquidInteractive
import kotlinx.coroutines.launch

/**
 * 1:1 复刻创建新 Bot 页（5+5+3 造型矩阵 + 6×2 12 色盘 + 右上角切换「建群聊」）。
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun CreateBotSheet(
    store: AppStore,
    onDismiss: () -> Unit,
    onCreated: (WireBot) -> Unit,
    onSwitchToNewGroup: () -> Unit,
) {
    val c = LocalGrokColors.current
    val scope = rememberCoroutineScope()
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)

    var name by remember { mutableStateOf("") }
    var selectedShape by remember { mutableStateOf(MascotSilhouette.CLOVER) }
    var selectedSwatch by remember { mutableStateOf(BotPaletteSwatch.ALL[10]) } // 亮粉
    var creating by remember { mutableStateOf(false) }
    var errorMsg by remember { mutableStateOf<String?>(null) }

    val shapeRows = remember {
        listOf(
            listOf(MascotSilhouette.CIRCLE, MascotSilhouette.CLOUD, MascotSilhouette.SQUIRCLE, MascotSilhouette.FOUR_POINT, MascotSilhouette.CLOVER),
            listOf(MascotSilhouette.HEART, MascotSilhouette.FLOWER, MascotSilhouette.DROP, MascotSilhouette.CAPSULE, MascotSilhouette.TRIANGLE),
            listOf(MascotSilhouette.SHIELD, MascotSilhouette.STAR, MascotSilhouette.HEXAGON),
        )
    }
    val swatchRows = remember {
        listOf(
            BotPaletteSwatch.ALL.subList(0, 6),
            BotPaletteSwatch.ALL.subList(6, 12),
        )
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
                .imePadding()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 22.dp, vertical = 14.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(18.dp),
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
                Text("创建新 Bot", fontSize = 17.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)
                Spacer(modifier = Modifier.weight(1f))
                Text(
                    text = "建群聊",
                    fontSize = 13.5.sp,
                    fontWeight = FontWeight.Medium,
                    color = c.secondaryInk,
                    modifier = Modifier
                        .grokLiquidInteractive(freeDrag = true, pressScale = 1.08f, maxStretch = 0.28f, maxShiftDp = 10f, onClick = onSwitchToNewGroup)
                        .grokFloatingGlass(CircleShape, elevation = 5.dp)
                        .padding(horizontal = 12.dp, vertical = 7.dp),
                )
            }

            // 居中大预览吉祥物
            Box(
                modifier = Modifier.padding(vertical = 10.dp),
                contentAlignment = Alignment.Center,
            ) {
                BotMascotPreview(
                    silhouette = selectedShape,
                    swatch = selectedSwatch,
                    size = 94.dp,
                )
            }

            // 居中圆角名字输入框
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(16.dp))
                    .background(c.cardSurface)
                    .padding(horizontal = 16.dp, vertical = 15.dp),
                contentAlignment = Alignment.Center,
            ) {
                if (name.isEmpty()) {
                    Text("为 Bot 取个名字", fontSize = 17.sp, color = c.tertiaryInk)
                }
                BasicTextField(
                    value = name,
                    onValueChange = { name = it },
                    singleLine = true,
                    textStyle = TextStyle(
                        color = c.primaryInk,
                        fontSize = 17.sp,
                        fontWeight = FontWeight.Medium,
                        textAlign = TextAlign.Center,
                    ),
                    cursorBrush = SolidColor(selectedSwatch.color),
                    modifier = Modifier.fillMaxWidth(),
                )
            }

            // 5+5+3 造型矩阵
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                for (row in shapeRows) {
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        for (shape in row) {
                            val selected = shape == selectedShape
                            Box(
                                modifier = Modifier
                                    .size(50.dp)
                                    .grokLiquidInteractive(freeDrag = false, pressScale = 1.12f, maxStretch = 0.28f, maxShiftDp = 8f) {
                                        selectedShape = shape
                                    }
                                    .clip(RoundedCornerShape(16.dp))
                                    .background(if (selected) c.cardSurface else Color.Transparent)
                                    .border(
                                        width = if (selected) 1.5.dp else 0.dp,
                                        color = if (selected) c.secondaryInk.copy(alpha = 0.45f) else Color.Transparent,
                                        shape = RoundedCornerShape(16.dp),
                                    ),
                                contentAlignment = Alignment.Center,
                            ) {
                                BotMascotPreview(
                                    silhouette = shape,
                                    swatch = selectedSwatch,
                                    size = 36.dp,
                                )
                            }
                        }
                    }
                }
            }

            // 6×2 色盘
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                for (row in swatchRows) {
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(18.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        for (swatch in row) {
                            val selected = swatch.id == selectedSwatch.id
                            Box(
                                modifier = Modifier
                                    .size(36.dp)
                                    .grokLiquidInteractive(freeDrag = false, pressScale = 1.14f, maxStretch = 0.30f, maxShiftDp = 8f) {
                                        selectedSwatch = swatch
                                    }
                                    .clip(CircleShape)
                                    .border(
                                        width = if (selected) 2.dp else 0.dp,
                                        color = if (selected) c.secondaryInk.copy(alpha = 0.55f) else Color.Transparent,
                                        shape = CircleShape,
                                    ),
                                contentAlignment = Alignment.Center,
                            ) {
                                Box(
                                    modifier = Modifier
                                        .size(28.dp)
                                        .clip(CircleShape)
                                        .background(swatch.color),
                                )
                            }
                        }
                    }
                }
            }

            if (!errorMsg.isNullOrEmpty()) {
                Text(errorMsg!!, fontSize = 13.sp, color = c.danger)
            }

            // 底部全宽创建胶囊按钮（液态随指形变）
            val canCreate = name.trim().isNotEmpty() && !creating
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(52.dp)
                    .grokLiquidInteractive(enabled = canCreate, freeDrag = false, pressScale = 1.045f, maxStretch = 0.18f, maxShiftDp = 8f) {
                        creating = true
                        errorMsg = null
                        scope.launch {
                            try {
                                val created = store.createBot(
                                    name = name.trim(),
                                    color = selectedSwatch.mausColor,
                                    mascotBody = selectedShape.serverBodyId,
                                    localShapeId = selectedShape.id,
                                    mascotBodyColor = selectedSwatch.hex,
                                    mascotFaceColor = if (selectedSwatch.faceIsDark) "black" else "white",
                                )
                                onCreated(created)
                            } catch (e: Throwable) {
                                errorMsg = e.localizedMessage ?: "创建失败"
                            } finally {
                                creating = false
                            }
                        }
                    }
                    .clip(CircleShape)
                    .background(
                        if (canCreate) (if (c.isDark) Color.White else Color(0xFF111318))
                        else c.secondaryInk.copy(alpha = 0.45f)
                    ),
                contentAlignment = Alignment.Center,
            ) {
                if (creating) {
                    CircularProgressIndicator(
                        strokeWidth = 2.2.dp,
                        color = if (c.isDark) Color(0xFF111318) else Color.White,
                        modifier = Modifier.size(20.dp),
                    )
                } else {
                    Text(
                        text = "创建",
                        fontSize = 16.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = if (canCreate && c.isDark) Color(0xFF111318) else Color.White,
                    )
                }
            }
        }
    }
}

/** 新建多人群聊弹窗。 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun NewGroupSheet(
    store: AppStore,
    onDismiss: () -> Unit,
    onCreated: (WireGroup) -> Unit,
) {
    val c = LocalGrokColors.current
    val scope = rememberCoroutineScope()
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)

    var name by remember { mutableStateOf("") }
    var selectedIds by remember { mutableStateOf<Set<String>>(emptySet()) }
    var responderKind by remember { mutableStateOf("everyone") }
    var creating by remember { mutableStateOf(false) }
    var errorMsg by remember { mutableStateOf<String?>(null) }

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
                .imePadding()
                .padding(horizontal = 20.dp, vertical = 14.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Box(
                    modifier = Modifier
                        .size(36.dp)
                        .grokLiquidInteractive(freeDrag = true, pressScale = 1.09f, maxStretch = 0.30f, maxShiftDp = 11f, onClick = onDismiss)
                        .grokFloatingGlass(CircleShape, elevation = 5.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(Icons.Rounded.Close, contentDescription = "关闭", tint = c.primaryInk, modifier = Modifier.size(18.dp))
                }
                Spacer(modifier = Modifier.weight(1f))
                Text("新建群聊", fontSize = 17.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)
                Spacer(modifier = Modifier.weight(1f))
                Spacer(modifier = Modifier.size(36.dp))
            }

            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(14.dp))
                    .background(c.cardSurface)
                    .padding(horizontal = 14.dp, vertical = 13.dp),
            ) {
                if (name.isEmpty()) Text("群聊名称（如：科研推进）", fontSize = 15.5.sp, color = c.tertiaryInk)
                BasicTextField(
                    value = name,
                    onValueChange = { name = it },
                    singleLine = true,
                    textStyle = TextStyle(color = c.primaryInk, fontSize = 15.5.sp),
                    cursorBrush = SolidColor(c.accent),
                    modifier = Modifier.fillMaxWidth(),
                )
            }

            Text("默认回复方式", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = c.secondaryInk)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                listOf("everyone" to "所有成员并行回复", "mentions" to "仅回复被 @ 的成员").forEach { (kind, label) ->
                    val sel = responderKind == kind
                    Text(
                        text = label,
                        fontSize = 13.sp,
                        fontWeight = if (sel) FontWeight.SemiBold else FontWeight.Medium,
                        color = if (sel) Color.White else c.primaryInk,
                        modifier = Modifier
                            .grokLiquidInteractive(freeDrag = false) { responderKind = kind }
                            .clip(CircleShape)
                            .background(if (sel) c.accent else c.cardSurface)
                            .padding(horizontal = 13.dp, vertical = 8.dp),
                    )
                }
            }

            Text("选择群成员（已选 ${selectedIds.size} 位）", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = c.secondaryInk)
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .weight(1f, fill = false)
                    .verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                for (bot in store.bots) {
                    val checked = selectedIds.contains(bot.id)
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .grokLiquidInteractive(freeDrag = false, pressScale = 1.03f, maxStretch = 0.14f, maxShiftDp = 5f) {
                                selectedIds = if (checked) selectedIds - bot.id else selectedIds + bot.id
                            }
                            .clip(RoundedCornerShape(14.dp))
                            .background(if (checked) c.accent.copy(alpha = 0.12f) else c.cardSurface)
                            .padding(horizontal = 12.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        BotMascotAvatar(bot = bot, store = store, size = 34.dp)
                        Text(bot.name, fontSize = 15.sp, fontWeight = FontWeight.Medium, color = c.primaryInk, modifier = Modifier.weight(1f))
                        if (checked) {
                            Icon(Icons.Rounded.Check, contentDescription = null, tint = c.accent, modifier = Modifier.size(20.dp))
                        }
                    }
                }
            }

            if (!errorMsg.isNullOrEmpty()) Text(errorMsg!!, fontSize = 13.sp, color = c.danger)

            val canCreate = name.trim().isNotEmpty() && selectedIds.isNotEmpty() && !creating
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(50.dp)
                    .grokLiquidInteractive(enabled = canCreate, freeDrag = true, pressScale = 1.045f, maxStretch = 0.18f, maxShiftDp = 8f) {
                        creating = true
                        errorMsg = null
                        scope.launch {
                            try {
                                val resp = if (responderKind == "mentions") GroupDefaultResponder.MENTIONS else GroupDefaultResponder.EVERYONE
                                val created = store.createGroup(name.trim(), selectedIds.toList(), null, resp)
                                if (created != null) onCreated(created) else onDismiss()
                            } catch (e: Throwable) {
                                errorMsg = e.localizedMessage ?: "建群失败"
                            } finally {
                                creating = false
                            }
                        }
                    }
                    .clip(CircleShape)
                    .background(if (canCreate) c.accent else c.raisedSurface),
                contentAlignment = Alignment.Center,
            ) {
                if (creating) {
                    CircularProgressIndicator(strokeWidth = 2.dp, color = Color.White, modifier = Modifier.size(20.dp))
                } else {
                    Text(
                        text = "创建群聊",
                        fontSize = 16.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = if (canCreate) Color.White else c.tertiaryInk,
                    )
                }
            }
        }
    }
}
