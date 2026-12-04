package dev.openmausbot.android.ui.components

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChanged
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.openmausbot.android.ui.theme.GlisseGlassVariant
import dev.openmausbot.android.ui.theme.LocalGrokColors
import dev.openmausbot.android.ui.theme.glisseLensRefract
import dev.openmausbot.android.ui.theme.glisseOpticalRimOverlay
import dev.openmausbot.android.ui.theme.grokFloatingGlass
import kotlinx.coroutines.launch
import kotlin.math.abs
import kotlin.math.roundToInt

/**
 * Glisse 标志性「可拖动折射透镜分段控制栏」（与 iOS `GlisseSegmentedControl` 1:1 对齐）：
 * - 支持轻点切换，也支持直接按住选中玻璃胶囊左右丝滑拖曳；
 * - 拖动抬升瞬间胶囊向四周膨大变通透，Android 13+ 通过 AGSL `GLISSE_LENS_REFRACT_AGSL`
 *   真实弯曲折射放大下方分段文字并闪耀 RGB 彩虹色散与 45° 双光源亮边；
 * - 松手以 Glisse 解析吸附弹簧（`stiffness=1024, dampingRatio=0.92`）Q 弹落位。
 */
@Composable
fun <T> GlisseSegmentedControl(
    items: List<T>,
    selected: T,
    onSelect: (T) -> Unit,
    labelOf: (T) -> String,
    modifier: Modifier = Modifier,
    dotColorOf: ((T) -> Color?)? = null,
    horizontalPadding: Dp = 10.dp,
    verticalPadding: Dp = 6.5.dp,
) {
    val c = LocalGrokColors.current
    val haptic = LocalHapticFeedback.current
    val density = LocalDensity.current
    val scope = rememberCoroutineScope()

    val currentItems by rememberUpdatedState(items)
    val currentOnSelect by rememberUpdatedState(onSelect)

    var boxSize by remember { mutableStateOf(IntSize.Zero) }
    var isDragging by remember { mutableStateOf(false) }
    val selectedIndex = items.indexOf(selected).coerceAtLeast(0)

    val centerXAnim = remember { Animatable(0f) }
    val liftAnim = remember { Animatable(0f) }

    val padPx = with(density) { 3.dp.toPx() }
    val growXPx = with(density) { 12.dp.toPx() }
    val growYPx = with(density) { 9.dp.toPx() }

    LaunchedEffect(selectedIndex, boxSize.width, items.size) {
        if (!isDragging && boxSize.width > 0 && items.isNotEmpty()) {
            val segW = boxSize.width.toFloat() / items.size.toFloat()
            val targetX = segW * (selectedIndex + 0.5f)
            if (centerXAnim.value <= 0.5f) {
                centerXAnim.snapTo(targetX)
            } else {
                centerXAnim.animateTo(targetX, spring(dampingRatio = 0.92f, stiffness = 1024f))
            }
        }
    }

    val segW = if (boxSize.width > 0 && items.isNotEmpty()) boxSize.width.toFloat() / items.size.toFloat() else 0f
    val activeCenterX = if (centerXAnim.value > 0.5f) centerXAnim.value else segW * (selectedIndex + 0.5f)
    val lift = liftAnim.value.coerceIn(0f, 1.2f)
    val lensW = (segW - padPx * 2f + growXPx * lift).coerceAtLeast(24f)
    val lensH = (boxSize.height.toFloat() - padPx * 2f + growYPx * lift).coerceAtLeast(20f)

    Box(
        modifier = modifier
            .onSizeChanged { boxSize = it }
            .grokFloatingGlass(CircleShape, elevation = 8.dp, variant = GlisseGlassVariant.REGULAR)
            .pointerInput(items.size) {
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    val list = currentItems
                    if (list.isEmpty() || size.width <= 0) return@awaitEachGesture
                    val w = size.width.toFloat()
                    val sw = w / list.size.toFloat()
                    val minX = sw * 0.5f
                    val maxX = w - sw * 0.5f

                    isDragging = true
                    haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                    scope.launch {
                        liftAnim.animateTo(1f, spring(dampingRatio = 0.92f, stiffness = 576f))
                    }

                    var lastIdx = (down.position.x / sw).toInt().coerceIn(0, list.lastIndex)
                    currentOnSelect(list[lastIdx])

                    fun clampWithRubber(rawX: Float): Float = when {
                        rawX < minX -> minX - (minX - rawX) * 0.18f
                        rawX > maxX -> maxX + (rawX - maxX) * 0.18f
                        else -> rawX
                    }

                    scope.launch {
                        centerXAnim.animateTo(
                            clampWithRubber(down.position.x),
                            spring(dampingRatio = 0.94f, stiffness = 2500f),
                        )
                    }
                    down.consume()

                    var finalX = down.position.x
                    while (true) {
                        val event = awaitPointerEvent()
                        val change = event.changes.firstOrNull { it.id == down.id } ?: break
                        if (!change.pressed) {
                            finalX = change.position.x
                            change.consume()
                            break
                        }
                        if (change.positionChanged()) change.consume()
                        finalX = change.position.x
                        val idx = (finalX / sw).toInt().coerceIn(0, list.lastIndex)
                        if (idx != lastIdx) {
                            lastIdx = idx
                            haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            currentOnSelect(list[idx])
                        }
                        scope.launch {
                            centerXAnim.snapTo(clampWithRubber(finalX))
                        }
                    }

                    val targetIdx = (finalX / sw).toInt().coerceIn(0, list.lastIndex)
                    currentOnSelect(list[targetIdx])
                    isDragging = false
                    scope.launch {
                        launch {
                            centerXAnim.animateTo(
                                sw * (targetIdx + 0.5f),
                                spring(dampingRatio = 0.92f, stiffness = 1024f),
                            )
                        }
                        launch {
                            liftAnim.animateTo(0f, spring(dampingRatio = 0.92f, stiffness = 676f))
                        }
                    }
                }
            },
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .glisseLensRefract(
                    enabled = lift > 0.04f,
                    containerSize = Size(boxSize.width.toFloat(), boxSize.height.toFloat()),
                    lensCenter = Offset(activeCenterX, boxSize.height * 0.5f),
                    lensHalfSize = Size(lensW * 0.5f, lensH * 0.5f),
                    lensRadius = lensH * 0.5f,
                    depth = 0.55f,
                    bend = 0.95f,
                    dispersion = 1.65f,
                    zoom = 1.12f,
                    rimShine = if (c.isDark) 0.48f else 0.70f,
                    lift = lift,
                ),
        ) {
            // 静止态液态高亮底丸（拖拽抬升时淡出，完全交给 AGSL 折射玻璃透镜接管）
            if (boxSize.width > 0 && lift < 0.85f) {
                val pillW = with(density) { (segW - padPx * 2f).coerceAtLeast(20f).toDp() }
                val pillH = with(density) { (boxSize.height - padPx * 2f).coerceAtLeast(20f).toDp() }
                val leftPx = (activeCenterX - (segW - padPx * 2f) * 0.5f).roundToInt()
                val topPx = padPx.roundToInt()
                Box(
                    modifier = Modifier
                        .offset { IntOffset(leftPx, topPx) }
                        .width(pillW)
                        .height(pillH)
                        .alpha((1f - lift * 1.15f).coerceIn(0f, 1f))
                        .shadow(2.dp, CircleShape, ambientColor = Color.Black.copy(alpha = if (c.isDark) 0.35f else 0.09f))
                        .clip(CircleShape)
                        .background(if (c.isDark) Color.White.copy(alpha = 0.16f) else Color.White.copy(alpha = 0.94f))
                        .glisseOpticalRimOverlay(
                            rimShine = if (c.isDark) 0.45f else 0.65f,
                            dispersion = 0.90f,
                            lift = 0.25f,
                        ),
                )
            }

            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(3.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                for ((idx, item) in items.withIndex()) {
                    val active = idx == selectedIndex
                    val dot = dotColorOf?.invoke(item)
                    Row(
                        modifier = Modifier
                            .weight(1f)
                            .padding(horizontal = horizontalPadding, vertical = verticalPadding),
                        horizontalArrangement = Arrangement.Center,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            text = labelOf(item),
                            fontSize = 13.sp,
                            fontWeight = if (active) FontWeight.SemiBold else FontWeight.Medium,
                            color = if (active) c.primaryInk else c.secondaryInk,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        if (dot != null) {
                            Box(
                                modifier = Modifier
                                    .padding(start = 4.dp)
                                    .size(5.5.dp)
                                    .clip(CircleShape)
                                    .background(dot),
                            )
                        }
                    }
                }
            }
        }
    }
}

/**
 * Glisse 标志性「按住化作晶莹折射玻璃透镜」开关（与 iOS `GlisseLiquidSwitch` 1:1 对齐）：
 * - 静止态：纯白温润胶囊滑块；
 * - 按住或左右滑动瞬间：滑块放大越出轨道边缘，白色实心面淡出至 16%，
 *   通过 AGSL `GLISSE_LENS_REFRACT_AGSL` 真实折射放大下方绿/灰轨道并呈现 RGB 色散与 45° 双光源高光！
 */
@Composable
fun GlisseLiquidSwitch(
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
) {
    val c = LocalGrokColors.current
    val haptic = LocalHapticFeedback.current
    val density = LocalDensity.current
    val scope = rememberCoroutineScope()

    val currentChecked by rememberUpdatedState(checked)
    val currentEnabled by rememberUpdatedState(enabled)
    val currentOnChange by rememberUpdatedState(onCheckedChange)

    val totalW = 62.dp
    val totalH = 36.dp
    val trackW = 54.dp
    val trackH = 30.dp
    val thumbRestW = 32.dp
    val thumbRestH = 24.dp
    val travelDp = 17.dp

    val totalWPx = with(density) { totalW.toPx() }
    val totalHPx = with(density) { totalH.toPx() }
    val travelPx = with(density) { travelDp.toPx() }
    val thumbRestWPx = with(density) { thumbRestW.toPx() }
    val thumbRestHPx = with(density) { thumbRestH.toPx() }

    val progressAnim = remember { Animatable(if (checked) 1f else 0f) }
    val liftAnim = remember { Animatable(0f) }
    var isDragging by remember { mutableStateOf(false) }

    LaunchedEffect(checked) {
        if (!isDragging) {
            progressAnim.animateTo(
                if (checked) 1f else 0f,
                animationSpec = spring(dampingRatio = 0.88f, stiffness = 1000f),
            )
        }
    }

    val progress = progressAnim.value.coerceIn(-0.18f, 1.18f)
    val lift = liftAnim.value.coerceIn(0f, 1.1f)
    val minCX = totalWPx * 0.5f - travelPx * 0.5f
    val maxCX = totalWPx * 0.5f + travelPx * 0.5f
    val cxPx = minCX + (maxCX - minCX) * progress
    val thumbWPx = thumbRestWPx * (1f + 0.24f * lift)
    val thumbHPx = thumbRestHPx * (1f + 0.32f * lift)

    Box(
        modifier = modifier
            .size(width = totalW, height = totalH)
            .alpha(if (enabled) 1f else 0.48f)
            .pointerInput(Unit) {
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    if (!currentEnabled) return@awaitEachGesture
                    isDragging = true
                    down.consume()
                    haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                    scope.launch {
                        // 对齐 Glisse Switch 抬升弹簧 [2000, 80 -> dampingRatio≈0.894]
                        liftAnim.animateTo(1f, spring(dampingRatio = 0.894f, stiffness = 2000f))
                    }

                    val startX = down.position.x
                    val startProg = if (currentChecked) 1f else 0f
                    var totalDx = 0f
                    while (true) {
                        val event = awaitPointerEvent()
                        val change = event.changes.firstOrNull { it.id == down.id } ?: break
                        if (!change.pressed) {
                            totalDx = change.position.x - startX
                            change.consume()
                            break
                        }
                        if (change.positionChanged()) change.consume()
                        totalDx = change.position.x - startX
                        val rawP = startProg + totalDx / travelPx.coerceAtLeast(1f)
                        val rubberP = when {
                            rawP < 0f -> rawP * 0.16f
                            rawP > 1f -> 1f + (rawP - 1f) * 0.16f
                            else -> rawP
                        }
                        scope.launch { progressAnim.snapTo(rubberP) }
                    }

                    isDragging = false
                    val nextChecked = if (abs(totalDx) < with(density) { 6.dp.toPx() }) {
                        !currentChecked
                    } else {
                        progressAnim.value >= 0.5f
                    }
                    if (nextChecked != currentChecked) {
                        haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                        currentOnChange(nextChecked)
                    }
                    scope.launch {
                        launch {
                            progressAnim.animateTo(
                                if (nextChecked) 1f else 0f,
                                spring(dampingRatio = 0.88f, stiffness = 1000f),
                            )
                        }
                        launch {
                            liftAnim.animateTo(0f, spring(dampingRatio = 0.88f, stiffness = 1000f))
                        }
                    }
                }
            },
        contentAlignment = Alignment.Center,
    ) {
        // 轨道层（按住时通过 AGSL 7-Tap 透镜真实弯曲折射放大 + RGB 色散）
        Box(
            modifier = Modifier
                .fillMaxSize()
                .glisseLensRefract(
                    enabled = lift > 0.05f,
                    containerSize = Size(totalWPx, totalHPx),
                    lensCenter = Offset(cxPx, totalHPx * 0.5f),
                    lensHalfSize = Size(thumbWPx * 0.5f, thumbHPx * 0.5f),
                    lensRadius = thumbHPx * 0.5f,
                    depth = 0.45f,
                    bend = 1.15f,
                    dispersion = 1.55f,
                    zoom = 1.22f,
                    rimShine = 0.86f,
                    lift = lift,
                ),
            contentAlignment = Alignment.Center,
        ) {
            Box(
                modifier = Modifier
                    .size(width = trackW, height = trackH)
                    .clip(CircleShape)
                    .background(
                        if (progress > 0.5f) Color(0xFF34C759)
                        else if (c.isDark) Color.White.copy(alpha = 0.22f)
                        else Color.Black.copy(alpha = 0.16f)
                    )
                    .border(
                        width = 0.7.dp,
                        color = Color.Black.copy(alpha = if (c.isDark) 0.28f else 0.08f),
                        shape = CircleShape,
                    ),
            )
        }

        // 白色滑块实心面（按住瞬间淡出至 16%，显露透明玻璃折射透镜）
        val thumbWDp = with(density) { thumbWPx.toDp() }
        val thumbHDp = with(density) { thumbHPx.toDp() }
        val offsetXPx = (cxPx - totalWPx * 0.5f).roundToInt()
        Box(
            modifier = Modifier
                .offset { IntOffset(offsetXPx, 0) }
                .size(width = thumbWDp, height = thumbHDp)
                .shadow(
                    elevation = if (lift > 0.2f) 8.dp else 3.dp,
                    shape = CircleShape,
                    ambientColor = Color.Black.copy(alpha = 0.22f),
                    spotColor = Color.Black.copy(alpha = 0.22f),
                )
                .clip(CircleShape)
                .background(Color.White.copy(alpha = (0.98f - 0.82f * lift).coerceIn(0.16f, 0.98f)))
                .glisseOpticalRimOverlay(
                    rimShine = 0.35f + 0.58f * lift,
                    dispersion = 0.35f + 1.10f * lift,
                    lift = lift,
                    touchX = 0.25f,
                    touchY = 0.25f,
                )
                .border(
                    width = (0.6f + 0.6f * lift).dp,
                    color = Color.White.copy(alpha = 0.38f + 0.38f * lift),
                    shape = CircleShape,
                ),
        )
    }
}

/**
 * Glisse 实景液态玻璃把玩卡片（置于 Android 设置页，与 iOS `GlissePlaygroundCard` 1:1 对齐）：
 * 按住多彩光波壁纸上的液态玻璃透镜自由拖动，实时欣赏 AGSL 7-Tap 光谱色散、
 * 穹顶向心折射、中心放大与 45° 双光源菲涅尔亮边。
 */
@Composable
fun GlissePlaygroundCard(
    modifier: Modifier = Modifier,
) {
    val c = LocalGrokColors.current
    val haptic = LocalHapticFeedback.current
    val density = LocalDensity.current
    val scope = rememberCoroutineScope()

    val demoTabs = remember { listOf("对话", "Chrome", "液态玻璃") }
    var selectedDemoIdx by remember { mutableIntStateOf(2) }
    var demoSwitchOn by remember { mutableStateOf(true) }

    var canvasSize by remember { mutableStateOf(IntSize.Zero) }
    val lensNormX = remember { Animatable(0.5f) }
    val lensNormY = remember { Animatable(0.48f) }
    val liftAnim = remember { Animatable(0f) }

    val lensWPx = with(density) { (104f + 10f * liftAnim.value).dp.toPx() }
    val lensHPx = with(density) { (58f + 6f * liftAnim.value).dp.toPx() }
    val w = canvasSize.width.toFloat().coerceAtLeast(1f)
    val h = canvasSize.height.toFloat().coerceAtLeast(1f)
    val cx = (lensNormX.value * w).coerceIn(lensWPx * 0.5f + 8f, (w - lensWPx * 0.5f - 8f).coerceAtLeast(lensWPx * 0.5f + 8f))
    val cy = (lensNormY.value * h).coerceIn(lensHPx * 0.5f + 8f, (h - lensHPx * 0.5f - 8f).coerceAtLeast(lensHPx * 0.5f + 8f))

    Column(
        modifier = modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(18.dp))
            .background(c.cardSurface)
            .padding(12.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(156.dp)
                .clip(RoundedCornerShape(14.dp))
                .onSizeChanged { canvasSize = it }
                .pointerInput(Unit) {
                    awaitEachGesture {
                        val down = awaitFirstDown(requireUnconsumed = false)
                        down.consume()
                        haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                        scope.launch {
                            liftAnim.animateTo(1f, spring(dampingRatio = 0.601f, stiffness = 515f))
                        }

                        fun moveTo(pos: Offset) {
                            val cw = size.width.toFloat().coerceAtLeast(1f)
                            val ch = size.height.toFloat().coerceAtLeast(1f)
                            val nx = (pos.x / cw).coerceIn(0.14f, 0.86f)
                            val ny = (pos.y / ch).coerceIn(0.22f, 0.78f)
                            scope.launch {
                                launch { lensNormX.snapTo(nx) }
                                launch { lensNormY.snapTo(ny) }
                            }
                        }

                        moveTo(down.position)
                        while (true) {
                            val event = awaitPointerEvent()
                            val change = event.changes.firstOrNull { it.id == down.id } ?: break
                            if (!change.pressed) {
                                change.consume()
                                break
                            }
                            if (change.positionChanged()) change.consume()
                            moveTo(change.position)
                        }

                        scope.launch {
                            liftAnim.animateTo(0f, spring(dampingRatio = 0.373f, stiffness = 250f))
                        }
                    }
                }
                .glisseLensRefract(
                    enabled = canvasSize.width > 20 && canvasSize.height > 20,
                    containerSize = Size(w, h),
                    lensCenter = Offset(cx, cy),
                    lensHalfSize = Size(lensWPx * 0.5f, lensHPx * 0.5f),
                    lensRadius = lensHPx * 0.5f,
                    depth = 0.55f,
                    bend = 1.75f,
                    dispersion = 1.65f,
                    zoom = 1.28f,
                    rimShine = 0.88f,
                    lift = liftAnim.value,
                ),
            contentAlignment = Alignment.Center,
        ) {
            // 苹果风流体光波壁纸
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(
                        Brush.linearGradient(
                            colors = listOf(
                                Color(0xFF0B1026),
                                Color(0xFF261447),
                                Color(0xFFA83254),
                                Color(0xFFFF6B35),
                            ),
                        )
                    ),
            )
            Box(
                modifier = Modifier
                    .size(210.dp)
                    .offset(x = (-54).dp, y = (-22).dp)
                    .background(
                        Brush.radialGradient(
                            colors = listOf(Color(0xEBFFBE0B), Color.Transparent),
                        )
                    ),
            )
            Box(
                modifier = Modifier
                    .size(200.dp)
                    .offset(x = 76.dp, y = 24.dp)
                    .background(
                        Brush.radialGradient(
                            colors = listOf(Color(0xD900F5D4), Color.Transparent),
                        )
                    ),
            )
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                Text(
                    text = "Liquid Glass",
                    fontSize = 22.sp,
                    fontWeight = FontWeight.Bold,
                    color = Color.White.copy(alpha = 0.94f),
                )
                Text(
                    text = "按住并拖动这颗玻璃透镜感受真实折射与色散",
                    fontSize = 11.5.sp,
                    fontWeight = FontWeight.Medium,
                    color = Color.White.copy(alpha = 0.80f),
                )
            }
        }

        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            GlisseSegmentedControl(
                items = demoTabs,
                selected = demoTabs[selectedDemoIdx],
                onSelect = { selectedDemoIdx = demoTabs.indexOf(it).coerceAtLeast(0) },
                labelOf = { it },
                horizontalPadding = 8.dp,
                verticalPadding = 6.dp,
                modifier = Modifier.weight(1f),
            )
            GlisseLiquidSwitch(
                checked = demoSwitchOn,
                onCheckedChange = { demoSwitchOn = it },
            )
        }
    }
}
