package dev.openmausbot.android.ui.theme

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.spring
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.exp
import kotlin.math.hypot
import kotlin.math.sqrt

/**
 * 1:1 复刻苹果 iOS 26 / Grok Bot「液态玻璃长按随手指拉成椭圆」交互修饰符：
 * - 手指按下瞬间弹性果冻微膨（~1.07x）并触发柔和触觉反馈，指尖处浮现镜面高光；
 * - 手指按住向 360° 任意方向滑动拉扯时，通过旋转坐标系沿拖拽轴拉伸 + 垂直轴泊松守恒收窄，
 *   让圆形与胶囊按钮自然形变为晶莹饱满的液态椭圆并顺指微移；
 * - 松手以高弹性果冻弹簧 Q 弹回弹；拖离取消阈值自动回弹不误触发；
 * - `freeDrag = true` 适用于顶栏/底栏/悬浮按钮；`freeDrag = false` 适用于列表/滚动页内按钮，绝不卡顿翻页。
 */
fun Modifier.grokLiquidInteractive(
    enabled: Boolean = true,
    freeDrag: Boolean = true,
    pressScale: Float = if (freeDrag) 1.075f else 1.055f,
    maxStretch: Float = if (freeDrag) 0.30f else 0.22f,
    maxShiftDp: Float = if (freeDrag) 11f else 7.5f,
    onLongClick: (() -> Unit)? = null,
    onClick: () -> Unit,
): Modifier = composed {
    val c = LocalGrokColors.current
    val haptic = LocalHapticFeedback.current
    val density = LocalDensity.current
    val scope = rememberCoroutineScope()

    val currentEnabled by rememberUpdatedState(enabled)
    val currentOnClick by rememberUpdatedState(onClick)
    val currentOnLongClick by rememberUpdatedState(onLongClick)

    val pressAnim = remember { Animatable(0f) }
    val dragXAnim = remember { Animatable(0f) }
    val dragYAnim = remember { Animatable(0f) }
    var pressed by remember { mutableStateOf(false) }
    var touchX by remember { mutableFloatStateOf(0.5f) }
    var touchY by remember { mutableFloatStateOf(0.5f) }

    val maxShiftPx = with(density) { maxShiftDp.dp.toPx() }
    val cancelDistPx = with(density) { 82.dp.toPx() }
    val scrollYieldPx = with(density) { 18.dp.toPx() }
    val stiffnessPx = with(density) { 44.dp.toPx() }

    fun springBack() {
        pressed = false
        scope.launch {
            // 对齐 Glisse 触摸果冻回弹解析弹簧 [stiffness=250, damping=11.8 -> dampingRatio≈0.373]
            launch {
                pressAnim.animateTo(
                    0f,
                    animationSpec = spring(dampingRatio = 0.373f, stiffness = 250f),
                )
            }
            launch {
                dragXAnim.animateTo(
                    0f,
                    animationSpec = spring(dampingRatio = 0.373f, stiffness = 250f),
                )
            }
            launch {
                dragYAnim.animateTo(
                    0f,
                    animationSpec = spring(dampingRatio = 0.373f, stiffness = 250f),
                )
            }
        }
    }

    this
        .zIndex(if (pressed || pressAnim.value > 0.05f) 16f else 0f)
        .drawWithContent {
            val p = pressAnim.value.coerceAtLeast(0f)
            val dx = dragXAnim.value
            val dy = dragYAnim.value
            val dist = hypot(dx, dy)

            if (p <= 0.002f && dist <= 0.3f) {
                drawContent()
                return@drawWithContent
            }

            val baseScale = 1f + (pressScale - 1f) * p
            val stretchFactor = 1f + maxStretch * (1f - exp(-dist / stiffnessPx)) * p.coerceIn(0f, 1f)
            val sx = baseScale * stretchFactor
            val sy = baseScale / sqrt(stretchFactor)
            val angleDeg = if (dist > 0.5f) (atan2(dy, dx) * 180.0 / PI).toFloat() else 0f

            val shiftX = rubberDamp(dx, maxShiftPx, stiffnessPx) * p.coerceIn(0f, 1f)
            val shiftY = rubberDamp(dy, maxShiftPx, stiffnessPx) * p.coerceIn(0f, 1f)
            val pivot = Offset(size.width * 0.5f, size.height * 0.5f)

            withTransform({
                translate(left = shiftX, top = shiftY)
                if (dist > 0.5f) {
                    rotate(degrees = angleDeg, pivot = pivot)
                    scale(scaleX = sx, scaleY = sy, pivot = pivot)
                    rotate(degrees = -angleDeg, pivot = pivot)
                } else {
                    scale(scaleX = baseScale, scaleY = baseScale, pivot = pivot)
                }
            }) {
                this@drawWithContent.drawContent()

                // Glisse 按压态指尖焦散高光 + 45° 双光源 RGB 棱镜色散亮边
                if (p > 0.04f) {
                    val liftFactor = p.coerceIn(0f, 1f)
                    val lightCenter = Offset(
                        x = (touchX * size.width).coerceIn(0f, size.width),
                        y = (touchY * size.height).coerceIn(0f, size.height),
                    )
                    val radius = maxOf(size.width, size.height) * 0.78f
                    val alpha = (if (c.isDark) 0.26f else 0.44f) * liftFactor
                    val corner = minOf(size.width, size.height) * 0.48f
                    val cr = CornerRadius(corner, corner)
                    drawRoundRect(
                        brush = Brush.radialGradient(
                            colors = listOf(Color.White.copy(alpha = alpha), Color.Transparent),
                            center = lightCenter,
                            radius = radius.coerceAtLeast(1f),
                        ),
                        cornerRadius = cr,
                    )
                    drawRoundRect(
                        brush = Brush.linearGradient(
                            colors = listOf(
                                Color.White.copy(alpha = 0.72f * liftFactor),
                                Color(0xFF7DD3FC).copy(alpha = 0.34f * liftFactor),
                                Color(0xFFFDA4AF).copy(alpha = 0.30f * liftFactor),
                                Color.White.copy(alpha = 0.48f * liftFactor),
                            ),
                            start = Offset.Zero,
                            end = Offset(size.width, size.height),
                        ),
                        cornerRadius = cr,
                        style = Stroke(width = 2.4f),
                    )
                }
            }
        }
        .pointerInput(freeDrag) {
            awaitEachGesture {
                val down = awaitFirstDown(requireUnconsumed = !freeDrag)
                if (!currentEnabled) return@awaitEachGesture

                val startPos = down.position
                val w = size.width.coerceAtLeast(1).toFloat()
                val h = size.height.coerceAtLeast(1).toFloat()
                touchX = (startPos.x / w).coerceIn(0f, 1f)
                touchY = (startPos.y / h).coerceIn(0f, 1f)
                pressed = true
                haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)

                scope.launch {
                    // 对齐 Glisse 触摸按压解析弹簧 [stiffness=515, damping=27.3 -> dampingRatio≈0.601]
                    pressAnim.animateTo(
                        1f,
                        animationSpec = spring(dampingRatio = 0.601f, stiffness = 515f),
                    )
                }

                var longPressed = false
                var longPressJob: Job? = null
                if (currentOnLongClick != null) {
                    longPressJob = scope.launch {
                        delay(420L)
                        if (pressed && hypot(dragXAnim.value, dragYAnim.value) < scrollYieldPx) {
                            longPressed = true
                            haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                            currentOnLongClick?.invoke()
                        }
                    }
                }

                var cancelledByScroll = false
                var lastOffset = startPos
                var dragSnapJob: Job? = null
                if (freeDrag) down.consume()

                while (true) {
                    val event = awaitPointerEvent()
                    val change = event.changes.firstOrNull { it.id == down.id } ?: break
                    if (!change.pressed) {
                        lastOffset = change.position
                        if (freeDrag) change.consume()
                        break
                    }
                    if (!freeDrag && change.isConsumed) {
                        cancelledByScroll = true
                        break
                    }
                    lastOffset = change.position
                    val dx = lastOffset.x - startPos.x
                    val dy = lastOffset.y - startPos.y

                    if (!freeDrag && abs(dy) > scrollYieldPx && abs(dy) > abs(dx) * 1.25f) {
                        // 列表垂直滑屏优先让位给 ScrollView/LazyColumn，绝不卡死滚动
                        cancelledByScroll = true
                        break
                    }

                    if (freeDrag && change.positionChanged()) {
                        change.consume()
                    }
                    touchX = (lastOffset.x / w).coerceIn(0f, 1f)
                    touchY = (lastOffset.y / h).coerceIn(0f, 1f)
                    dragSnapJob?.cancel()
                    dragSnapJob = scope.launch {
                        dragXAnim.snapTo(dx)
                        dragYAnim.snapTo(dy)
                    }
                }

                longPressJob?.cancel()
                dragSnapJob?.cancel()
                val finalDist = hypot(lastOffset.x - startPos.x, lastOffset.y - startPos.y)
                springBack()

                if (!cancelledByScroll && !longPressed && currentEnabled && finalDist < cancelDistPx) {
                    currentOnClick()
                }
            }
        }
}

private fun rubberDamp(delta: Float, limit: Float, stiffness: Float): Float {
    val sign = if (delta < 0f) -1f else 1f
    return sign * limit * (1f - exp(-abs(delta) / stiffness))
}
