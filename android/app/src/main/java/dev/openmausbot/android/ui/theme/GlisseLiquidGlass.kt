package dev.openmausbot.android.ui.theme

import android.graphics.RenderEffect as AndroidRenderEffect
import android.graphics.RuntimeShader
import android.os.Build
import androidx.annotation.RequiresApi
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ShaderBrush
import androidx.compose.ui.graphics.asComposeRenderEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer

/**
 * Glisse 液态玻璃三档材质预设（与 iOS `GlisseGlassVariant` 1:1 对齐）：
 * - CLEAR：高度通透玻璃（悬浮圆钮、分段透镜与轻量徽章）
 * - STANDARD：控件默认液态玻璃（轻透玻璃 + 45° 双光源菲涅尔亮边 + RGB 棱镜边缘色散）
 * - REGULAR：厚实磨砂液态玻璃（底部悬浮输入条、搜索框与容器栏）
 */
enum class GlisseGlassVariant {
    CLEAR,
    STANDARD,
    REGULAR,
}

/**
 * AGSL（SkSL）光学薄膜着色器：1:1 对齐 iOS `GlisseLiquidGlass.metal` 的 `glisseGlassRim`。
 * 仅使用纯标准 AGSL 语法（无 f/h 后缀），在 Android 13+ (API 33+) 硬件加速运行。
 */
private const val GLISSE_GLASS_RIM_AGSL = """
uniform float2 uSize;
uniform float uCornerRadius;
uniform float uIsDark;
uniform float uRimShine;
uniform float uDispersion;
uniform float uLift;
uniform float2 uTouchNorm;

float roundedBoxSDF(float2 p, float2 halfSize, float radius) {
    float r = clamp(radius, 1.0, min(halfSize.x, halfSize.y));
    float2 q = abs(p) - (halfSize - float2(r));
    return length(max(q, float2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

float2 roundedBoxNormal(float2 p, float2 halfSize, float radius) {
    float eps = 0.75;
    float dx = roundedBoxSDF(p + float2(eps, 0.0), halfSize, radius)
             - roundedBoxSDF(p - float2(eps, 0.0), halfSize, radius);
    float dy = roundedBoxSDF(p + float2(0.0, eps), halfSize, radius)
             - roundedBoxSDF(p - float2(0.0, eps), halfSize, radius);
    float2 g = float2(dx, dy);
    float len = length(g);
    return len > 0.0001 ? (g / len) : float2(0.0, -1.0);
}

half4 main(float2 fragCoord) {
    if (uSize.x < 2.0 || uSize.y < 2.0) {
        return half4(0.0);
    }
    float2 halfSize = uSize * 0.5;
    float2 p = fragCoord - halfSize;
    float edge = roundedBoxSDF(p, halfSize, uCornerRadius);
    if (edge > 0.75) {
        return half4(0.0);
    }

    float insideMask = clamp(1.0 - smoothstep(-0.35, 0.65, edge), 0.0, 1.0);
    float2 outDir = roundedBoxNormal(p, halfSize, uCornerRadius);

    // 45° 左上主光 + 右下 0.62x 辅回光菲涅尔边缘高光
    float keyLight = max(0.0, dot(outDir, float2(-0.70710678, -0.70710678)));
    float fillLight = max(0.0, dot(outDir, float2(0.70710678, 0.70710678)));
    float directional = 0.28 + 0.72 * max(keyLight, 0.62 * fillLight);

    float minDim = min(uSize.x, uSize.y);
    float distIn = max(0.0, -edge);
    float lineWidth = max(2.2, minDim * 0.045);
    float glowWidth = max(7.0, minDim * 0.16);

    float sharpLine = clamp(1.0 - distIn / lineWidth, 0.0, 1.0);
    float innerGlow = clamp(1.0 - distIn / glowWidth, 0.0, 1.0);
    float rimEnvelope = max(sharpLine * sharpLine, 0.42 * innerGlow * innerGlow);

    float topBottomBias = pow(max(abs(outDir.y), 0.0001), 2.3);
    float alongBand = 0.30 * exp(-distIn / 4.2) * clamp(1.0 - distIn / 14.0, 0.0, 1.0) * topBottomBias;

    float liftBoost = 1.0 + 0.55 * clamp(uLift, 0.0, 1.2);
    float specular = (uRimShine * directional * rimEnvelope + uRimShine * alongBand) * liftBoost;

    // 光学棱镜 RGB 边缘色散镶边
    float bevelWidth = max(5.0, min(22.0, minDim * 0.24));
    float bevelBand = clamp(1.0 - distIn / bevelWidth, 0.0, 1.0);
    float bevelCurve = bevelBand * bevelBand * (1.0 - 0.55 * sharpLine);
    float dispPhase = dot(outDir, float2(0.82, -0.57));
    float dispStrength = uDispersion * (0.13 + 0.24 * clamp(uLift, 0.0, 1.0)) * bevelCurve;

    float3 prismTint = float3(
        max(0.0, dispPhase) * 1.15 + 0.15,
        (1.0 - abs(dispPhase)) * 0.75 + 0.20,
        max(0.0, -dispPhase) * 1.25 + 0.18
    );
    float3 prismLight = prismTint * dispStrength;

    // 指尖动态焦散高光
    float caustic = 0.0;
    if (uLift > 0.01) {
        float2 touchPos = float2(uTouchNorm.x * uSize.x, uTouchNorm.y * uSize.y);
        float dTouch = length(fragCoord - touchPos);
        float touchRadius = max(uSize.x, uSize.y) * 0.72;
        float falloff = clamp(1.0 - dTouch / max(touchRadius, 1.0), 0.0, 1.0);
        caustic = falloff * falloff * clamp(uLift, 0.0, 1.0) * (uIsDark > 0.5 ? 0.28 : 0.44);
    }

    float3 lightRGB = float3(1.0) * (specular + caustic) + prismLight;
    float outAlpha = clamp(specular + caustic + dispStrength * 0.75, 0.0, 0.90) * insideMask;
    float3 premul = clamp(lightRGB * insideMask, 0.0, 1.0);
    return half4(half(premul.r), half(premul.g), half(premul.b), half(outAlpha));
}
"""

/**
 * AGSL（SkSL）真实 7-Tap 光谱色散 + 连续穹顶背景折射透镜着色器：
 * 1:1 移植 Glisse WebGL2 着色器与 iOS Metal `glisseLensRefract`。
 */
private const val GLISSE_LENS_REFRACT_AGSL = """
uniform shader content;
uniform float2 uSize;
uniform float2 uLensCenter;
uniform float2 uLensHalfSize;
uniform float uLensRadius;
uniform float uDepth;
uniform float uBend;
uniform float uDispersion;
uniform float uZoom;
uniform float uIsDark;
uniform float uRimShine;
uniform float uLift;

float roundedBoxSDF(float2 p, float2 halfSize, float radius) {
    float r = clamp(radius, 1.0, min(halfSize.x, halfSize.y));
    float2 q = abs(p) - (halfSize - float2(r));
    return length(max(q, float2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

float2 roundedBoxNormal(float2 p, float2 halfSize, float radius) {
    float eps = 0.85;
    float dx = roundedBoxSDF(p + float2(eps, 0.0), halfSize, radius)
             - roundedBoxSDF(p - float2(eps, 0.0), halfSize, radius);
    float dy = roundedBoxSDF(p + float2(0.0, eps), halfSize, radius)
             - roundedBoxSDF(p - float2(0.0, eps), halfSize, radius);
    float2 g = float2(dx, dy);
    float len = length(g);
    return len > 0.0001 ? (g / len) : float2(0.0, -1.0);
}

half4 main(float2 fragCoord) {
    float2 p = fragCoord - uLensCenter;
    float edge = roundedBoxSDF(p, uLensHalfSize, uLensRadius);

    if (edge > 0.8) {
        half4 bg = content.eval(fragCoord);
        float shadowDist = roundedBoxSDF(p - float2(0.0, 10.0 + 8.0 * uLift), uLensHalfSize, uLensRadius);
        float shadowSoft = exp(-max(0.0, shadowDist) / (18.0 + 12.0 * uLift)) * (uIsDark > 0.5 ? 0.34 : 0.18);
        float factor = 1.0 - shadowSoft * smoothstep(0.0, 3.0, edge);
        return half4(bg.rgb * half(factor), bg.a);
    }

    float2 outDir = roundedBoxNormal(p, uLensHalfSize, uLensRadius);
    float minDim = min(uLensHalfSize.x, uLensHalfSize.y) * 2.0;
    float depthPx = max(10.0, uDepth * minDim * 0.5);
    float bendPx = uBend * min(48.0, minDim * 0.24);
    float effectiveZoom = max(0.55, uZoom + 0.14 * uLift);

    float x = clamp(-edge / depthPx, 0.0, 1.0);
    float dome = 1.0 - sqrt(max(0.0, (2.0 - x) * x));
    float pull = bendPx * dome;

    float2 baseCoord = uLensCenter + p / effectiveZoom - outDir * pull;
    float2 spread = outDir * pull * (0.22 * uDispersion);

    half4 s0 = content.eval(clamp(baseCoord - spread, float2(0.0), uSize));
    half4 s1 = content.eval(clamp(baseCoord - spread * 0.6667, float2(0.0), uSize));
    half4 s2 = content.eval(clamp(baseCoord - spread * 0.3333, float2(0.0), uSize));
    half4 s3 = content.eval(clamp(baseCoord, float2(0.0), uSize));
    half4 s4 = content.eval(clamp(baseCoord + spread * 0.3333, float2(0.0), uSize));
    half4 s5 = content.eval(clamp(baseCoord + spread * 0.6667, float2(0.0), uSize));
    half4 s6 = content.eval(clamp(baseCoord + spread, float2(0.0), uSize));

    float r = (float(s0.r) + float(s1.r) * 0.6667 + float(s2.r) * 0.3333) * 0.5;
    float g = (float(s1.g) * 0.3333 + float(s2.g) * 0.6667 + float(s3.g) + float(s4.g) * 0.6667 + float(s5.g) * 0.3333) / 3.0;
    float b = (float(s4.b) * 0.3333 + float(s5.b) * 0.6667 + float(s6.b)) * 0.5;
    float3 rgb = float3(r, g, b);

    float gain = uIsDark > 0.5 ? 1.08 : 1.03;
    rgb = clamp(rgb * gain, 0.0, 1.0);
    float luma = dot(rgb, float3(0.2126, 0.7152, 0.0722));
    rgb = clamp(mix(float3(luma), rgb, 1.55), 0.0, 1.0);

    float3 glassTint = uIsDark > 0.5 ? float3(0.16, 0.17, 0.21) : float3(1.0, 1.0, 1.0);
    float tintOpacity = uIsDark > 0.5 ? 0.14 : 0.16;
    rgb = mix(rgb, glassTint, tintOpacity);

    float keyLight = max(0.0, dot(outDir, float2(-0.70710678, -0.70710678)));
    float fillLight = max(0.0, dot(outDir, float2(0.70710678, 0.70710678)));
    float distIn = max(0.0, -edge);
    float sharpLine = clamp(1.0 - distIn / max(2.8, minDim * 0.03), 0.0, 1.0);
    float innerGlow = clamp(1.0 - distIn / max(9.0, minDim * 0.12), 0.0, 1.0);
    float lit = uRimShine * (1.0 + 0.32 * uLift)
              * (0.30 + 0.70 * max(keyLight, 0.62 * fillLight))
              * max(sharpLine * sharpLine, 0.45 * innerGlow * innerGlow);

    float topSheen = exp(-distIn / 10.0) * max(0.0, -outDir.y) * 0.22;
    rgb = clamp(rgb + float3(lit + topSheen), 0.0, 1.0);

    float aa = smoothstep(-0.8, 0.8, edge);
    if (aa > 0.001) {
        half4 rawBg = content.eval(fragCoord);
        rgb = mix(rgb, float3(float(rawBg.r), float(rawBg.g), float(rawBg.b)), aa);
    }

    return half4(half(rgb.r), half(rgb.g), half(rgb.b), half(1.0));
}
"""

@RequiresApi(Build.VERSION_CODES.TIRAMISU)
private fun createRimRuntimeShader(): RuntimeShader? = runCatching {
    RuntimeShader(GLISSE_GLASS_RIM_AGSL)
}.getOrNull()

@RequiresApi(Build.VERSION_CODES.TIRAMISU)
private fun createLensRuntimeShader(): RuntimeShader? = runCatching {
    RuntimeShader(GLISSE_LENS_REFRACT_AGSL)
}.getOrNull()

@RequiresApi(Build.VERSION_CODES.TIRAMISU)
private fun buildLensRenderEffect(
    shader: RuntimeShader,
    size: Size,
    lensCenter: Offset,
    lensHalfSize: Size,
    lensRadius: Float,
    depth: Float,
    bend: Float,
    dispersion: Float,
    zoom: Float,
    isDark: Boolean,
    rimShine: Float,
    lift: Float,
): AndroidRenderEffect {
    shader.setFloatUniform("uSize", size.width.coerceAtLeast(1f), size.height.coerceAtLeast(1f))
    shader.setFloatUniform("uLensCenter", lensCenter.x, lensCenter.y)
    shader.setFloatUniform("uLensHalfSize", lensHalfSize.width.coerceAtLeast(1f), lensHalfSize.height.coerceAtLeast(1f))
    shader.setFloatUniform("uLensRadius", lensRadius.coerceAtLeast(1f))
    shader.setFloatUniform("uDepth", depth)
    shader.setFloatUniform("uBend", bend)
    shader.setFloatUniform("uDispersion", dispersion)
    shader.setFloatUniform("uZoom", zoom)
    shader.setFloatUniform("uIsDark", if (isDark) 1f else 0f)
    shader.setFloatUniform("uRimShine", rimShine)
    shader.setFloatUniform("uLift", lift)
    return AndroidRenderEffect.createRuntimeShaderEffect(shader, "content")
}

/**
 * Glisse 光学表面薄膜叠加修饰符：
 * - Android 13+ (API 33+) 硬件加速执行真实 AGSL `GLISSE_GLASS_RIM_AGSL`；
 * - Android 8~12 (API 26~32) 自动降级为高保真 Canvas 45° 双光源高光 + RGB 光学棱镜色散描边。
 */
fun Modifier.glisseOpticalRimOverlay(
    cornerRadiusPxHint: Float? = null,
    rimShine: Float = 0.50f,
    dispersion: Float = 0.90f,
    lift: Float = 0f,
    touchX: Float = 0.5f,
    touchY: Float = 0.5f,
): Modifier = composed {
    val c = LocalGrokColors.current
    val agslShader = remember {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) createRimRuntimeShader() else null
    }
    drawWithContent {
        drawContent()
        if (size.width < 2f || size.height < 2f) return@drawWithContent
        val resolvedCorner = (cornerRadiusPxHint ?: (minOf(size.width, size.height) * 0.5f))
            .coerceIn(1f, minOf(size.width, size.height) * 0.5f)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && agslShader != null) {
            agslShader.setFloatUniform("uSize", size.width, size.height)
            agslShader.setFloatUniform("uCornerRadius", resolvedCorner)
            agslShader.setFloatUniform("uIsDark", if (c.isDark) 1f else 0f)
            agslShader.setFloatUniform("uRimShine", rimShine)
            agslShader.setFloatUniform("uDispersion", dispersion)
            agslShader.setFloatUniform("uLift", lift)
            agslShader.setFloatUniform("uTouchNorm", touchX.coerceIn(0f, 1f), touchY.coerceIn(0f, 1f))
            drawRoundRect(
                brush = ShaderBrush(agslShader),
                cornerRadius = CornerRadius(resolvedCorner, resolvedCorner),
            )
        } else {
            // Android 8~12 高保真无损降级：45° 双光源高光 + 棱镜微色散边缘 + 指尖光晕
            val corner = CornerRadius(resolvedCorner, resolvedCorner)
            val edgeAlpha = (rimShine * (1f + 0.45f * lift)).coerceIn(0f, 0.92f)
            drawRoundRect(
                brush = Brush.linearGradient(
                    colors = listOf(
                        Color.White.copy(alpha = edgeAlpha),
                        Color(0xFF7DD3FC).copy(alpha = (dispersion * 0.14f * (0.6f + 0.6f * lift)).coerceIn(0f, 0.35f)),
                        Color(0xFFFDA4AF).copy(alpha = (dispersion * 0.12f * (0.6f + 0.6f * lift)).coerceIn(0f, 0.32f)),
                        Color.White.copy(alpha = edgeAlpha * 0.58f),
                    ),
                    start = Offset.Zero,
                    end = Offset(size.width, size.height),
                ),
                cornerRadius = corner,
                style = Stroke(width = (1.5f + lift).coerceAtMost(2.8f)),
            )
            if (lift > 0.04f) {
                val center = Offset(touchX.coerceIn(0f, 1f) * size.width, touchY.coerceIn(0f, 1f) * size.height)
                drawRoundRect(
                    brush = Brush.radialGradient(
                        colors = listOf(
                            Color.White.copy(alpha = (if (c.isDark) 0.24f else 0.40f) * lift.coerceIn(0f, 1f)),
                            Color.Transparent,
                        ),
                        center = center,
                        radius = maxOf(size.width, size.height) * 0.74f,
                    ),
                    cornerRadius = corner,
                )
            }
        }
    }
}

/**
 * Glisse 真实背景 7-Tap 光谱色散 + 穹顶折射透镜（Android 13+ AGSL RenderEffect 实时驱动，低版本无缝回退视觉高光透镜）。
 */
fun Modifier.glisseLensRefract(
    enabled: Boolean,
    containerSize: Size,
    lensCenter: Offset,
    lensHalfSize: Size,
    lensRadius: Float,
    depth: Float = 0.55f,
    bend: Float = 1.50f,
    dispersion: Float = 1.50f,
    zoom: Float = 1.22f,
    rimShine: Float = 0.80f,
    lift: Float = 0f,
): Modifier = composed {
    val c = LocalGrokColors.current
    val agslShader = remember {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) createLensRuntimeShader() else null
    }

    if (enabled && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && agslShader != null &&
        containerSize.width > 4f && containerSize.height > 4f &&
        lensHalfSize.width > 2f && lensHalfSize.height > 2f
    ) {
        graphicsLayer {
            val effect = buildLensRenderEffect(
                shader = agslShader,
                size = containerSize,
                lensCenter = lensCenter,
                lensHalfSize = lensHalfSize,
                lensRadius = lensRadius,
                depth = depth,
                bend = bend,
                dispersion = dispersion,
                zoom = zoom,
                isDark = c.isDark,
                rimShine = rimShine,
                lift = lift,
            )
            renderEffect = effect.asComposeRenderEffect()
        }
    } else if (enabled && lensHalfSize.width > 2f && lensHalfSize.height > 2f) {
        // Android 8~12 平滑降级：在透镜位置叠加透明亮边玻璃片与柔阴影
        drawWithContent {
            drawContent()
            val topLeft = Offset(lensCenter.x - lensHalfSize.width, lensCenter.y - lensHalfSize.height)
            val lensSize = Size(lensHalfSize.width * 2f, lensHalfSize.height * 2f)
            val cr = CornerRadius(lensRadius, lensRadius)
            drawRoundRect(
                brush = Brush.linearGradient(
                    colors = listOf(
                        Color.White.copy(alpha = if (c.isDark) 0.24f else 0.42f),
                        Color.White.copy(alpha = 0.06f),
                        Color.White.copy(alpha = if (c.isDark) 0.16f else 0.28f),
                    ),
                    start = topLeft,
                    end = Offset(topLeft.x + lensSize.width, topLeft.y + lensSize.height),
                ),
                topLeft = topLeft,
                size = lensSize,
                cornerRadius = cr,
            )
            drawRoundRect(
                brush = Brush.linearGradient(
                    colors = listOf(
                        Color.White.copy(alpha = 0.85f),
                        Color(0xFF7DD3FC).copy(alpha = 0.32f),
                        Color(0xFFFDA4AF).copy(alpha = 0.28f),
                        Color.White.copy(alpha = 0.65f),
                    ),
                    start = topLeft,
                    end = Offset(topLeft.x + lensSize.width, topLeft.y + lensSize.height),
                ),
                topLeft = topLeft,
                size = lensSize,
                cornerRadius = cr,
                style = Stroke(width = 2.4f),
            )
        }
    } else {
        this
    }
}
