package dev.openmausbot.android.ui.components

import android.graphics.Bitmap
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Groups
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import dev.openmausbot.android.core.models.MausColor
import dev.openmausbot.android.core.models.WireBot
import dev.openmausbot.android.core.models.WireGroup
import dev.openmausbot.android.core.state.RoomAvatarGridPlan
import dev.openmausbot.android.state.AppStore
import dev.openmausbot.android.ui.theme.GrokPalette
import dev.openmausbot.android.ui.theme.LocalGrokColors
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.sin

/** 自动带 Bearer 鉴权的原生异步图片视图（优先同步命中内存 LRU 缓存，滚屏零闪屏、零高度跳动）。 */
@Composable
fun AuthenticatedImage(
    store: AppStore,
    path: String,
    modifier: Modifier = Modifier,
    contentScale: ContentScale = ContentScale.Crop,
    placeholder: @Composable () -> Unit = {},
) {
    var bitmap by remember(path) { mutableStateOf(store.cachedBitmap(path)) }
    LaunchedEffect(path) {
        if (bitmap == null) {
            bitmap = store.loadBitmap(path)
        }
    }
    val bmp = bitmap
    if (bmp != null) {
        Image(
            bitmap = bmp.asImageBitmap(),
            contentDescription = null,
            contentScale = contentScale,
            modifier = modifier,
        )
    } else {
        Box(modifier = modifier, contentAlignment = Alignment.Center) {
            placeholder()
        }
    }
}

/** 13 款圆润有机几何吉祥物轮廓（1:1 对齐 iOS 创建新 Bot 5+5+3 造型矩阵）。 */
enum class MascotSilhouette(val id: String, val serverBodyId: String) {
    CIRCLE("circle", "circle"),
    CLOUD("cloud", "blob"),
    SQUIRCLE("squircle", "squircle"),
    FOUR_POINT("fourPoint", "diamond"),
    CLOVER("clover", "blob"),
    HEART("heart", "drop"),
    FLOWER("flower", "blob"),
    DROP("drop", "drop"),
    CAPSULE("capsule", "capsule"),
    TRIANGLE("triangle", "cursor"),
    SHIELD("shield", "shield"),
    STAR("star", "star"),
    HEXAGON("hexagon", "hexagon");

    companion object {
        fun resolve(localShape: String?, serverBody: String?, seed: String): MascotSilhouette {
            if (!localShape.isNullOrEmpty()) {
                entries.firstOrNull { it.id == localShape }?.let { return it }
            }
            if (!serverBody.isNullOrEmpty()) {
                when (serverBody.lowercase()) {
                    "circle" -> return CIRCLE
                    "blob" -> return CLOUD
                    "squircle" -> return SQUIRCLE
                    "diamond" -> return FOUR_POINT
                    "drop" -> return DROP
                    "capsule" -> return CAPSULE
                    "cursor" -> return TRIANGLE
                    "shield" -> return SHIELD
                    "star" -> return STAR
                    "hexagon" -> return HEXAGON
                }
            }
            val defaults = listOf(CIRCLE, DROP, TRIANGLE, CLOUD, SQUIRCLE, CLOVER, HEXAGON, CAPSULE)
            var hash = 0
            for (ch in seed) {
                hash = (hash * 31) + ch.code
            }
            return defaults[abs(hash) % defaults.size]
        }
    }
}

/** 创建新 Bot 页 12 款色盘（6 × 2），1:1 复刻 iOS 色板。 */
data class BotPaletteSwatch(
    val id: String,
    val hex: String,
    val mausColor: MausColor,
    val faceIsDark: Boolean,
) {
    val color: Color get() = GrokPalette.parseHex(hex) ?: Color(0xFF3B82F6)

    companion object {
        val ALL: List<BotPaletteSwatch> = listOf(
            BotPaletteSwatch("obsidian", "#0b0c0f", MausColor.CHROME, false),
            BotPaletteSwatch("cocoa", "#825634", MausColor.ORANGE, false),
            BotPaletteSwatch("crimson", "#ff2647", MausColor.RED, false),
            BotPaletteSwatch("tangerine", "#ff5a00", MausColor.ORANGE, false),
            BotPaletteSwatch("amber", "#ff9900", MausColor.YELLOW, false),
            BotPaletteSwatch("sunflower", "#ffd400", MausColor.YELLOW, true),
            BotPaletteSwatch("emerald", "#00c85b", MausColor.GREEN, false),
            BotPaletteSwatch("mint", "#00b89c", MausColor.TEAL, false),
            BotPaletteSwatch("azure", "#0088ff", MausColor.BLUE, false),
            BotPaletteSwatch("lavender", "#9365ff", MausColor.PURPLE, false),
            BotPaletteSwatch("magenta", "#ff2689", MausColor.PINK, false),
            BotPaletteSwatch("slate", "#7c8087", MausColor.SILVER, false),
        )
    }
}

/**
 * 纯矢量有机几何吉祥物头像（支持 13 款轮廓、自定义头像图片、歪斜灵动双眸与思考呼吸光环）。
 */
@Composable
fun BotMascotAvatar(
    bot: WireBot,
    store: AppStore,
    size: Dp = 36.dp,
    working: Boolean = false,
    modifier: Modifier = Modifier,
) {
    BotMascotAvatarCore(
        name = bot.name,
        color = bot.mausColor,
        customBodyHex = bot.mascotBodyColor,
        serverBody = bot.mascotBody,
        localShapeId = store.localMascotShape(bot.id),
        faceIsDark = bot.mascotFaceColor.equals("black", ignoreCase = true),
        avatarUrl = bot.avatarUrl,
        store = store,
        size = size,
        working = working,
        modifier = modifier,
    )
}

@Composable
fun BotMascotAvatar(
    name: String,
    colorName: String?,
    size: Dp = 24.dp,
    working: Boolean = false,
    modifier: Modifier = Modifier,
) {
    BotMascotAvatarCore(
        name = name,
        color = MausColor.fromWire(colorName),
        customBodyHex = null,
        serverBody = null,
        localShapeId = null,
        faceIsDark = false,
        avatarUrl = null,
        store = null,
        size = size,
        working = working,
        modifier = modifier,
    )
}

@Composable
fun BotMascotPreview(
    silhouette: MascotSilhouette,
    swatch: BotPaletteSwatch,
    size: Dp,
    working: Boolean = false,
    modifier: Modifier = Modifier,
) {
    BotMascotAvatarCore(
        name = silhouette.id,
        color = swatch.mausColor,
        customBodyHex = swatch.hex,
        serverBody = silhouette.serverBodyId,
        localShapeId = silhouette.id,
        faceIsDark = swatch.faceIsDark,
        avatarUrl = null,
        store = null,
        size = size,
        working = working,
        modifier = modifier,
    )
}

@Composable
private fun BotMascotAvatarCore(
    name: String,
    color: MausColor,
    customBodyHex: String?,
    serverBody: String?,
    localShapeId: String?,
    faceIsDark: Boolean,
    avatarUrl: String?,
    store: AppStore?,
    size: Dp,
    working: Boolean,
    modifier: Modifier = Modifier,
) {
    val tint = remember(color, customBodyHex) { GrokPalette.colorFor(color, customBodyHex) }
    val silhouette = remember(localShapeId, serverBody, name) {
        MascotSilhouette.resolve(localShapeId, serverBody, name)
    }

    val pulseProgress: Float
    val spinDegrees: Float
    if (working) {
        val transition = rememberInfiniteTransition(label = "mascotWork")
        pulseProgress = transition.animateFloat(
            initialValue = 0f,
            targetValue = 1f,
            animationSpec = infiniteRepeatable(
                animation = tween(durationMillis = 1000),
                repeatMode = RepeatMode.Reverse,
            ),
            label = "pulseVal",
        ).value
        spinDegrees = transition.animateFloat(
            initialValue = 0f,
            targetValue = 360f,
            animationSpec = infiniteRepeatable(
                animation = tween(durationMillis = 2400, easing = LinearEasing),
                repeatMode = RepeatMode.Restart,
            ),
            label = "spinVal",
        ).value
    } else {
        pulseProgress = 0f
        spinDegrees = 0f
    }

    Box(
        modifier = modifier.size(size),
        contentAlignment = Alignment.Center,
    ) {
        if (working && size >= 28.dp) {
            Canvas(modifier = Modifier.size(size + 6.dp)) {
                val strokePx = (this.size.minDimension * 0.055f).coerceAtLeast(3.0f)
                val ringScale = 0.97f + 0.09f * pulseProgress
                val radius = (this.size.minDimension / 2f) * ringScale
                drawCircle(
                    color = tint.copy(alpha = 0.56f - 0.38f * pulseProgress),
                    radius = radius,
                    style = Stroke(width = strokePx),
                )
            }
        }

        Box(
            modifier = Modifier
                .size(size)
                .graphicsLayer { rotationZ = spinDegrees },
            contentAlignment = Alignment.Center,
        ) {
            if (!avatarUrl.isNullOrEmpty() && store != null) {
                AuthenticatedImage(
                    store = store,
                    path = avatarUrl,
                    modifier = Modifier
                        .fillMaxSize()
                        .clip(CircleShape),
                    placeholder = {
                        VectorMascotCanvas(
                            silhouette = silhouette,
                            tint = tint,
                            faceIsDark = faceIsDark,
                            working = working,
                            pulseProgress = pulseProgress,
                            modifier = Modifier.fillMaxSize(),
                        )
                    },
                )
            } else {
                VectorMascotCanvas(
                    silhouette = silhouette,
                    tint = tint,
                    faceIsDark = faceIsDark,
                    working = working,
                    pulseProgress = pulseProgress,
                    modifier = Modifier.fillMaxSize(),
                )
            }
        }
    }
}

@Composable
private fun VectorMascotCanvas(
    silhouette: MascotSilhouette,
    tint: Color,
    faceIsDark: Boolean,
    working: Boolean,
    pulseProgress: Float,
    modifier: Modifier = Modifier,
) {
    val eyeColor = if (faceIsDark) Color(0xEB111318) else Color(0xF7FFFFFF)

    Canvas(modifier = modifier) {
        val w = this.size.width
        val h = this.size.height
        val s = min(w, h)
        val cx = w / 2f
        val cy = h / 2f
        val r = s * 0.48f

        when (silhouette) {
            MascotSilhouette.CIRCLE -> {
                drawOval(
                    color = tint,
                    topLeft = Offset(w * 0.04f, h * 0.04f),
                    size = Size(w * 0.92f, h * 0.92f),
                )
            }

            MascotSilhouette.CLOUD -> {
                val lobes = listOf(
                    Triple(0.32f, 0.44f, 0.25f),
                    Triple(0.54f, 0.34f, 0.27f),
                    Triple(0.71f, 0.50f, 0.23f),
                    Triple(0.56f, 0.66f, 0.24f),
                    Triple(0.35f, 0.64f, 0.22f),
                )
                for ((lx, ly, rad) in lobes) {
                    drawCircle(color = tint, radius = s * rad, center = Offset(w * lx, h * ly))
                }
            }

            MascotSilhouette.SQUIRCLE -> {
                rotate(degrees = -12f, pivot = Offset(cx, cy)) {
                    val insetX = w * 0.10f
                    val insetY = h * 0.10f
                    drawRoundRect(
                        color = tint,
                        topLeft = Offset(insetX, insetY),
                        size = Size(w - insetX * 2, h - insetY * 2),
                        cornerRadius = CornerRadius(s * 0.22f, s * 0.22f),
                    )
                }
            }

            MascotSilhouette.FOUR_POINT -> {
                drawPath(buildSmoothStarPath(cx, cy, 4, r * 1.04f, r * 0.60f, -PI / 2.0), color = tint)
            }

            MascotSilhouette.CLOVER -> {
                rotate(degrees = -14f, pivot = Offset(cx, cy)) {
                    val offset = r * 0.36f
                    val lobeR = r * 0.54f
                    val angles = listOf(PI * 0.25, PI * 0.75, PI * 1.25, PI * 1.75)
                    for (a in angles) {
                        drawCircle(
                            color = tint,
                            radius = lobeR,
                            center = Offset(cx + cos(a).toFloat() * offset, cy + sin(a).toFloat() * offset),
                        )
                    }
                    drawCircle(color = tint, radius = lobeR * 0.85f, center = Offset(cx, cy))
                }
            }

            MascotSilhouette.HEART -> {
                rotate(degrees = -10f, pivot = Offset(cx, cy)) {
                    val p = Path().apply {
                        moveTo(cx, h * 0.88f)
                        cubicTo(w * 0.18f, h * 0.74f, w * 0.04f, h * 0.56f, w * 0.08f, h * 0.38f)
                        cubicTo(w * 0.12f, h * 0.14f, w * 0.40f, h * 0.10f, cx, h * 0.26f)
                        cubicTo(w * 0.60f, h * 0.10f, w * 0.88f, h * 0.14f, w * 0.92f, h * 0.38f)
                        cubicTo(w * 0.96f, h * 0.56f, w * 0.82f, h * 0.74f, cx, h * 0.88f)
                        close()
                    }
                    drawPath(p, color = tint)
                }
            }

            MascotSilhouette.FLOWER -> {
                val count = 6
                val offset = r * 0.42f
                val lobeR = r * 0.44f
                for (i in 0 until count) {
                    val a = i * (2 * PI / count) - PI / 2
                    drawCircle(
                        color = tint,
                        radius = lobeR,
                        center = Offset(cx + cos(a).toFloat() * offset, cy + sin(a).toFloat() * offset),
                    )
                }
                drawCircle(color = tint, radius = r * 0.62f, center = Offset(cx, cy))
            }

            MascotSilhouette.DROP -> {
                rotate(degrees = -12f, pivot = Offset(cx, cy)) {
                    val p = Path().apply {
                        moveTo(cx, h * 0.04f)
                        cubicTo(w * 0.78f, h * 0.24f, w * 0.92f, h * 0.44f, w * 0.92f, h * 0.62f)
                        cubicTo(w * 0.92f, h * 0.82f, w * 0.74f, h * 0.96f, cx, h * 0.96f)
                        cubicTo(w * 0.26f, h * 0.96f, w * 0.08f, h * 0.82f, w * 0.08f, h * 0.62f)
                        cubicTo(w * 0.08f, h * 0.44f, w * 0.22f, h * 0.24f, cx, h * 0.04f)
                        close()
                    }
                    drawPath(p, color = tint)
                }
            }

            MascotSilhouette.CAPSULE -> {
                rotate(degrees = -18f, pivot = Offset(cx, cy)) {
                    val pw = r * 1.90f
                    val ph = r * 1.28f
                    drawRoundRect(
                        color = tint,
                        topLeft = Offset(cx - pw / 2f, cy - ph / 2f),
                        size = Size(pw, ph),
                        cornerRadius = CornerRadius(ph / 2f, ph / 2f),
                    )
                }
            }

            MascotSilhouette.TRIANGLE -> {
                rotate(degrees = -14f, pivot = Offset(cx, cy)) {
                    drawPath(buildSmoothPolygonPath(cx, cy + r * 0.06f, 3, r * 1.02f, 0.34f, -PI / 2.0), color = tint)
                }
            }

            MascotSilhouette.SHIELD -> {
                rotate(degrees = -8f, pivot = Offset(cx, cy)) {
                    drawPath(buildSmoothPolygonPath(cx, cy + r * 0.02f, 5, r * 0.98f, 0.26f, -PI / 2.0), color = tint)
                }
            }

            MascotSilhouette.STAR -> {
                drawPath(buildSmoothStarPath(cx, cy, 6, r * 1.04f, r * 0.68f, -PI / 2.0), color = tint)
            }

            MascotSilhouette.HEXAGON -> {
                rotate(degrees = -10f, pivot = Offset(cx, cy)) {
                    drawPath(buildSmoothPolygonPath(cx, cy, 6, r * 0.98f, 0.24f, -PI / 2.0), color = tint)
                }
            }
        }

        // 俏皮微倾双胶囊眼神（神似原版 Grok Bot 吉祥物生命感）
        val eyeW = (s * 0.105f).coerceAtLeast(3.2f)
        val eyeH = (s * 0.235f).coerceAtLeast(6.5f)
        val eyeGap = (s * 0.115f).coerceAtLeast(3.5f)
        val bounceY = if (working) (-s * 0.04f + s * 0.07f * pulseProgress) else 0f
        val eyesCenter = Offset(cx + s * 0.11f, cy - s * 0.08f + bounceY)

        rotate(degrees = -14f, pivot = eyesCenter) {
            val leftEyeX = eyesCenter.x - eyeGap / 2f - eyeW
            val rightEyeX = eyesCenter.x + eyeGap / 2f
            val rightH = eyeH * 0.90f
            drawRoundRect(
                color = eyeColor,
                topLeft = Offset(leftEyeX, eyesCenter.y - eyeH / 2f),
                size = Size(eyeW, eyeH),
                cornerRadius = CornerRadius(eyeW / 2f, eyeW / 2f),
            )
            drawRoundRect(
                color = eyeColor,
                topLeft = Offset(rightEyeX, eyesCenter.y - rightH / 2f),
                size = Size(eyeW, rightH),
                cornerRadius = CornerRadius(eyeW / 2f, eyeW / 2f),
            )
        }
    }
}

private fun buildSmoothPolygonPath(
    cx: Float,
    cy: Float,
    sides: Int,
    radius: Float,
    cornerRoundness: Float,
    rotation: Double,
): Path {
    val pts = List(sides) { i ->
        val a = rotation + i * (2 * PI / sides)
        Offset(cx + cos(a).toFloat() * radius, cy + sin(a).toFloat() * radius)
    }
    return Path().apply {
        for (i in 0 until sides) {
            val prev = pts[(i - 1 + sides) % sides]
            val curr = pts[i]
            val next = pts[(i + 1) % sides]
            val start = Offset(
                curr.x + (prev.x - curr.x) * cornerRoundness,
                curr.y + (prev.y - curr.y) * cornerRoundness,
            )
            val end = Offset(
                curr.x + (next.x - curr.x) * cornerRoundness,
                curr.y + (next.y - curr.y) * cornerRoundness,
            )
            if (i == 0) moveTo(start.x, start.y) else lineTo(start.x, start.y)
            quadraticTo(curr.x, curr.y, end.x, end.y)
        }
        close()
    }
}

private fun buildSmoothStarPath(
    cx: Float,
    cy: Float,
    points: Int,
    outerRadius: Float,
    innerRadius: Float,
    rotation: Double,
): Path {
    val total = points * 2
    val pts = List(total) { i ->
        val rad = if (i % 2 == 0) outerRadius else innerRadius
        val a = rotation + i * (PI / points)
        Offset(cx + cos(a).toFloat() * rad, cy + sin(a).toFloat() * rad)
    }
    return Path().apply {
        val firstMid = Offset((pts[total - 1].x + pts[0].x) / 2f, (pts[total - 1].y + pts[0].y) / 2f)
        moveTo(firstMid.x, firstMid.y)
        for (i in 0 until total) {
            val curr = pts[i]
            val next = pts[(i + 1) % total]
            val mid = Offset((curr.x + next.x) / 2f, (curr.y + next.y) / 2f)
            quadraticTo(curr.x, curr.y, mid.x, mid.y)
        }
        close()
    }
}

/**
 * 群聊头像：支持自定义上传头像，否则按 1~6 宫格无框通透聚拢展示群成员有机头像（严格遵守最多 6 位成员，超出不显示）。
 */
@Composable
fun RoomAvatar(
    group: WireGroup,
    members: List<WireBot>,
    store: AppStore,
    size: Dp = 50.dp,
    working: Boolean = false,
    modifier: Modifier = Modifier,
) {
    val c = LocalGrokColors.current
    val shape = RoundedCornerShape(size * 0.30f)

    if (!group.avatarUrl.isNullOrEmpty()) {
        AuthenticatedImage(
            store = store,
            path = group.avatarUrl,
            modifier = modifier
                .size(size)
                .clip(shape)
                .border(
                    width = if (working) 1.5.dp else 0.6.dp,
                    color = if (working) c.accent.copy(alpha = 0.65f) else c.hairline,
                    shape = shape,
                ),
            placeholder = {
                RoomCollage(group, members, store, size)
            },
        )
    } else {
        RoomCollage(group, members, store, size, modifier)
    }
}

@Composable
private fun RoomCollage(
    group: WireGroup,
    members: List<WireBot>,
    store: AppStore,
    size: Dp,
    modifier: Modifier = Modifier,
) {
    val c = LocalGrokColors.current
    val visible = remember(members) { members.take(RoomAvatarGridPlan.MAX_VISIBLE_MEMBERS) }
    val plan = remember(visible.size) { RoomAvatarGridPlan.plan(visible.size) }
    val activeSet = remember(group) { group.activeThreadSpeakerIds.toSet() }

    if (visible.isEmpty()) {
        Box(
            modifier = modifier
                .size(size)
                .clip(RoundedCornerShape(size * 0.30f))
                .background(c.raisedSurface),
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                imageVector = Icons.Rounded.Groups,
                contentDescription = null,
                tint = c.secondaryInk,
                modifier = Modifier.size(size * 0.48f),
            )
        }
        return
    }

    val pad = (size * 0.03f).coerceAtLeast(1.dp)
    val gap = (size * 0.035f).coerceAtLeast(1.dp)
    val cellW = (size - pad * 2 - gap * (plan.columns - 1).coerceAtLeast(0)) / plan.columns.coerceAtLeast(1)
    val cellH = (size - pad * 2 - gap * (plan.rowCount - 1).coerceAtLeast(0)) / plan.rowCount.coerceAtLeast(1)
    val tileSize = minOf(cellW, cellH).coerceAtLeast(11.dp)

    Box(
        modifier = modifier.size(size),
        contentAlignment = Alignment.Center,
    ) {
        Column(
            modifier = Modifier.padding(pad),
            verticalArrangement = Arrangement.spacedBy(gap, Alignment.CenterVertically),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            for (row in plan.rows) {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(gap, Alignment.CenterHorizontally),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    for (idx in row) {
                        val bot = visible[idx]
                        BotMascotAvatar(
                            bot = bot,
                            store = store,
                            size = tileSize,
                            working = activeSet.contains(bot.id),
                        )
                    }
                }
            }
        }
    }
}
