package dev.openmausbot.android.ui.sheets

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Bolt
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Refresh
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.openmausbot.android.core.models.ModelSelection
import dev.openmausbot.android.state.AppStore
import dev.openmausbot.android.ui.components.BotMascotAvatar
import dev.openmausbot.android.ui.theme.LocalGrokColors
import dev.openmausbot.android.ui.theme.grokFloatingGlass
import dev.openmausbot.android.ui.theme.grokLiquidInteractive
import kotlinx.coroutines.launch

/**
 * 1:1 复刻 iOS `BotModelSheet.swift`：给每个 Bot 单独指定引擎、模型与思考速度档位，支持顶部一键提速。
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun BotModelSheet(
    store: AppStore,
    botId: String,
    onDismiss: () -> Unit,
) {
    val c = LocalGrokColors.current
    val scope = rememberCoroutineScope()
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val bot = store.bots.firstOrNull { it.id == botId }

    var selectedInstanceId by remember(botId) { mutableStateOf(bot?.modelSelection?.instanceId.orEmpty()) }
    var selectedModelId by remember(botId) { mutableStateOf(bot?.modelSelection?.model.orEmpty()) }
    var selectedEffort by remember(botId) { mutableStateOf(bot?.modelSelection?.effort) }
    var selectedVariant by remember(botId) { mutableStateOf(bot?.modelSelection?.variant) }
    var saving by remember { mutableStateOf(false) }
    var errorMsg by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(Unit) {
        if (store.instances.isEmpty()) {
            store.loadInstances()
        }
        if (selectedInstanceId.isEmpty()) {
            val first = store.availableInstances.firstOrNull()
            if (first != null) {
                selectedInstanceId = first.instanceId
                selectedModelId = first.models?.defaultModel ?: first.models?.options?.firstOrNull()?.id.orEmpty()
            }
        }
    }

    val currentInstance = store.availableInstances.firstOrNull { it.instanceId == selectedInstanceId }
        ?: store.availableInstances.firstOrNull()
    val modelOptions = currentInstance?.models?.options.orEmpty()
    val currentModel = modelOptions.firstOrNull { it.id == selectedModelId } ?: modelOptions.firstOrNull()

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
                .padding(horizontal = 18.dp, vertical = 14.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            // 顶栏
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
                if (bot != null) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(7.dp),
                    ) {
                        BotMascotAvatar(bot = bot, store = store, size = 24.dp)
                        Text(
                            text = "${bot.name} · 模型与速度",
                            fontSize = 16.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = c.primaryInk,
                        )
                    }
                }
                Spacer(modifier = Modifier.weight(1f))
                Box(
                    modifier = Modifier
                        .size(36.dp)
                        .grokLiquidInteractive(freeDrag = true, pressScale = 1.09f, maxStretch = 0.30f, maxShiftDp = 11f) {
                            scope.launch { store.loadInstances(fresh = true) }
                        }
                        .grokFloatingGlass(CircleShape, elevation = 5.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(Icons.Rounded.Refresh, contentDescription = "刷新模型", tint = c.primaryInk, modifier = Modifier.size(18.dp))
                }
            }

            // 顶部一键提速条
            if (bot != null) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(14.dp))
                        .background(c.accent.copy(alpha = 0.10f))
                        .padding(horizontal = 14.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Icon(Icons.Rounded.Bolt, contentDescription = null, tint = c.accent, modifier = Modifier.size(20.dp))
                    Column(modifier = Modifier.weight(1f)) {
                        Text("一键切换极速挡", fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)
                        Text("自动优选高速模型通道并降低思考深度", fontSize = 12.sp, color = c.secondaryInk)
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        listOf("low" to "极速", "medium" to "均衡").forEach { (lvl, label) ->
                            Text(
                                text = label,
                                fontSize = 12.5.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = Color.White,
                                modifier = Modifier
                                    .grokLiquidInteractive(enabled = !saving, freeDrag = false, pressScale = 1.08f, maxStretch = 0.26f) {
                                        val rec = store.recommendedFastSelection(bot, lvl) ?: return@grokLiquidInteractive
                                        saving = true
                                        scope.launch {
                                            try {
                                                store.updateBotModel(bot.id, rec)
                                                onDismiss()
                                            } catch (e: Throwable) {
                                                errorMsg = e.localizedMessage
                                            } finally {
                                                saving = false
                                            }
                                        }
                                    }
                                    .clip(CircleShape)
                                    .background(c.accent)
                                    .padding(horizontal = 10.dp, vertical = 5.dp),
                            )
                        }
                    }
                }
            }

            if (store.loadingInstances && store.availableInstances.isEmpty()) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(140.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    CircularProgressIndicator(strokeWidth = 2.5.dp, color = c.accent)
                }
            } else {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .weight(1f, fill = false)
                        .verticalScroll(rememberScrollState()),
                    verticalArrangement = Arrangement.spacedBy(14.dp),
                ) {
                    // 1. 引擎实例横向选择
                    Text("选择引擎", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = c.secondaryInk)
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .horizontalScroll(rememberScrollState()),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        for (inst in store.availableInstances) {
                            val selected = inst.instanceId == currentInstance?.instanceId
                            Text(
                                text = inst.displayName,
                                fontSize = 13.5.sp,
                                fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
                                color = if (selected) Color.White else c.primaryInk,
                                modifier = Modifier
                                    .grokLiquidInteractive(freeDrag = false, pressScale = 1.07f, maxStretch = 0.24f) {
                                        selectedInstanceId = inst.instanceId
                                        val nextModel = inst.models?.defaultModel ?: inst.models?.options?.firstOrNull()?.id.orEmpty()
                                        selectedModelId = nextModel
                                        selectedEffort = null
                                        selectedVariant = null
                                    }
                                    .clip(CircleShape)
                                    .background(if (selected) (if (c.isDark) c.accent else Color(0xFF111318)) else c.cardSurface)
                                    .padding(horizontal = 14.dp, vertical = 8.dp),
                            )
                        }
                    }

                    // 2. 模型列表
                    Text("选择模型", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = c.secondaryInk)
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        for (opt in modelOptions) {
                            val selected = opt.id == currentModel?.id
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .grokLiquidInteractive(freeDrag = false, pressScale = 1.03f, maxStretch = 0.14f, maxShiftDp = 5f) {
                                        selectedModelId = opt.id
                                        selectedEffort = opt.effortLevels?.firstOrNull { it == selectedEffort }
                                        selectedVariant = opt.variants?.firstOrNull { it.id == selectedVariant }?.id
                                    }
                                    .clip(RoundedCornerShape(14.dp))
                                    .background(if (selected) c.accent.copy(alpha = 0.12f) else c.cardSurface)
                                    .border(
                                        width = if (selected) 1.2.dp else 0.dp,
                                        color = if (selected) c.accent else Color.Transparent,
                                        shape = RoundedCornerShape(14.dp),
                                    )
                                    .padding(horizontal = 14.dp, vertical = 12.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                Column(modifier = Modifier.weight(1f)) {
                                    Row(
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                                    ) {
                                        Text(
                                            text = opt.label,
                                            fontSize = 15.sp,
                                            fontWeight = FontWeight.SemiBold,
                                            color = c.primaryInk,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis,
                                        )
                                        if (opt.isFastTier) {
                                            Text(
                                                text = "极速通道",
                                                fontSize = 10.5.sp,
                                                fontWeight = FontWeight.SemiBold,
                                                color = c.accent,
                                                modifier = Modifier
                                                    .clip(CircleShape)
                                                    .background(c.accent.copy(alpha = 0.14f))
                                                    .padding(horizontal = 7.dp, vertical = 2.dp),
                                            )
                                        }
                                    }
                                    Text(
                                        text = opt.id,
                                        fontSize = 12.sp,
                                        color = c.tertiaryInk,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                }
                                if (selected) {
                                    Icon(Icons.Rounded.Check, contentDescription = null, tint = c.accent, modifier = Modifier.size(20.dp))
                                }
                            }
                        }
                    }

                    // 3. 思考深度 / 变体档位
                    val variants = currentModel?.variants.orEmpty()
                    val efforts = currentModel?.effortLevels ?: currentInstance?.capabilities?.effortLevels.orEmpty()
                    if (variants.isNotEmpty()) {
                        Text("思考深度与速度", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = c.secondaryInk)
                        Row(
                            modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            for (v in variants) {
                                val selected = selectedVariant == v.id
                                Text(
                                    text = "${AppStore.speedLabel(v.id)} (${v.label})",
                                    fontSize = 13.sp,
                                    fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
                                    color = if (selected) Color.White else c.primaryInk,
                                    modifier = Modifier
                                        .grokLiquidInteractive(freeDrag = false, pressScale = 1.07f, maxStretch = 0.24f) {
                                            selectedVariant = v.id
                                            selectedEffort = null
                                        }
                                        .clip(CircleShape)
                                        .background(if (selected) c.accent else c.cardSurface)
                                        .padding(horizontal = 13.dp, vertical = 8.dp),
                                )
                            }
                        }
                    } else if (efforts.isNotEmpty()) {
                        Text("思考深度与速度", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = c.secondaryInk)
                        Row(
                            modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            for (e in efforts) {
                                val selected = selectedEffort == e
                                Text(
                                    text = AppStore.speedLabel(e),
                                    fontSize = 13.sp,
                                    fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
                                    color = if (selected) Color.White else c.primaryInk,
                                    modifier = Modifier
                                        .grokLiquidInteractive(freeDrag = false, pressScale = 1.07f, maxStretch = 0.24f) {
                                            selectedEffort = e
                                            selectedVariant = null
                                        }
                                        .clip(CircleShape)
                                        .background(if (selected) c.accent else c.cardSurface)
                                        .padding(horizontal = 14.dp, vertical = 8.dp),
                                )
                            }
                        }
                    }
                }
            }

            if (!errorMsg.isNullOrEmpty()) {
                Text(errorMsg!!, fontSize = 13.sp, color = c.danger)
            }

            // 确认保存按钮（液态随指形变）
            val canSave = currentInstance != null && currentModel != null && !saving && bot != null
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(50.dp)
                    .grokLiquidInteractive(enabled = canSave, freeDrag = true, pressScale = 1.045f, maxStretch = 0.18f, maxShiftDp = 8f) {
                        val inst = currentInstance ?: return@grokLiquidInteractive
                        val mod = currentModel ?: return@grokLiquidInteractive
                        val b = bot ?: return@grokLiquidInteractive
                        saving = true
                        errorMsg = null
                        scope.launch {
                            try {
                                store.updateBotModel(
                                    b.id,
                                    ModelSelection(inst.instanceId, mod.id, selectedEffort, selectedVariant),
                                )
                                onDismiss()
                            } catch (e: Throwable) {
                                errorMsg = e.localizedMessage ?: "保存模型失败"
                            } finally {
                                saving = false
                            }
                        }
                    }
                    .clip(CircleShape)
                    .background(if (canSave) (if (c.isDark) Color.White else Color(0xFF111318)) else c.raisedSurface),
                contentAlignment = Alignment.Center,
            ) {
                if (saving) {
                    CircularProgressIndicator(
                        strokeWidth = 2.dp,
                        color = if (c.isDark) Color(0xFF111318) else Color.White,
                        modifier = Modifier.size(20.dp),
                    )
                } else {
                    Text(
                        text = "应用此模型",
                        fontSize = 16.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = if (canSave) (if (c.isDark) Color(0xFF111318) else Color.White) else c.tertiaryInk,
                    )
                }
            }
        }
    }
}
