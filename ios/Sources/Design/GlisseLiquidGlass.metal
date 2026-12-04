#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>

using namespace metal;

/// 计算圆角矩形 / 胶囊 / 超椭圆近似的有符号距离（内部为负，边界为 0，外部为正）
static inline float glisseRoundedBoxSDF(float2 p, float2 halfSize, float radius) {
    float r = clamp(radius, 1.0f, min(halfSize.x, halfSize.y));
    float2 q = abs(p) - (halfSize - float2(r));
    return length(max(q, float2(0.0f))) + min(max(q.x, q.y), 0.0f) - r;
}

/// 通过对称中心差分获取平滑外法线（避免尖角除零 NaN）
static inline float2 glisseRoundedBoxNormal(float2 p, float2 halfSize, float radius) {
    const float eps = 0.75f;
    float dx = glisseRoundedBoxSDF(p + float2(eps, 0.0f), halfSize, radius)
             - glisseRoundedBoxSDF(p - float2(eps, 0.0f), halfSize, radius);
    float dy = glisseRoundedBoxSDF(p + float2(0.0f, eps), halfSize, radius)
             - glisseRoundedBoxSDF(p - float2(0.0f, eps), halfSize, radius);
    float2 g = float2(dx, dy);
    float len = length(g);
    return len > 1e-4f ? (g / len) : float2(0.0f, -1.0f);
}

/// Glisse 液态玻璃光学表面薄膜着色器（配合 `.colorEffect` 叠加于原生实时毛玻璃之上，绝不破坏系统 120Hz 背后透视）：
/// - 45° 左上主光 (-0.707, -0.707) + 右下 0.62x 辅回光菲涅尔边缘高光；
/// - 1.6pt 锐亮玻璃倒角细线 + 内部柔和泛光 + 顶部定向厚玻璃高光带；
/// - 基于 Snell IOR=1.5 斜率的光学棱镜 RGB 边缘色散镶边；
/// - 按压/拖拽时随指尖 (touchNorm) 与抬升系数 (lift) 流动的玻璃内部焦散高光。
[[stitchable]] half4 glisseGlassRim(
    float2 position,
    half4 color,
    float2 size,
    float cornerRadius,
    float isDark,
    float rimShine,
    float dispersion,
    float lift,
    float2 touchNorm
) {
    if (size.x < 2.0f || size.y < 2.0f) {
        return half4(0.0h);
    }

    float2 halfSize = size * 0.5f;
    float2 p = position - halfSize;
    float edge = glisseRoundedBoxSDF(p, halfSize, cornerRadius);
    if (edge > 0.75f) {
        return half4(0.0h);
    }

    // 边缘平滑抗锯齿遮罩
    float insideMask = clamp(1.0f - smoothstep(-0.35f, 0.65f, edge), 0.0f, 1.0f);
    float2 outDir = glisseRoundedBoxNormal(p, halfSize, cornerRadius);

    // 1. 45° 双光源菲涅尔反射（Glisse 核心光照模型）
    float keyLight = max(0.0f, dot(outDir, float2(-0.70710678f, -0.70710678f)));
    float fillLight = max(0.0f, dot(outDir, float2(0.70710678f, 0.70710678f)));
    float directional = 0.28f + 0.72f * max(keyLight, 0.62f * fillLight);

    float minDim = min(size.x, size.y);
    float distIn = max(0.0f, -edge);
    float lineWidth = 1.65f;
    float glowWidth = max(4.5f, minDim * 0.16f);

    float sharpLine = clamp(1.0f - distIn / lineWidth, 0.0f, 1.0f);
    float innerGlow = clamp(1.0f - distIn / glowWidth, 0.0f, 1.0f);
    float rimEnvelope = max(sharpLine * sharpLine, 0.42f * innerGlow * innerGlow);

    // 顶部/底部定向立体倒角高光带（还原 Glisse --lg-rim-lit: along）
    float topBottomBias = pow(max(abs(outDir.y), 1e-4f), 2.3f);
    float alongBand = 0.30f * exp(-distIn / 2.2f) * clamp(1.0f - distIn / 8.0f, 0.0f, 1.0f) * topBottomBias;

    float liftBoost = 1.0f + 0.55f * clamp(lift, 0.0f, 1.2f);
    float specular = (rimShine * directional * rimEnvelope + rimShine * alongBand) * liftBoost;

    // 2. 光学棱镜 RGB 边缘色散（紧贴倒角斜面的微彩光折射）
    float bevelWidth = max(3.0f, min(11.0f, minDim * 0.24f));
    float bevelBand = clamp(1.0f - distIn / bevelWidth, 0.0f, 1.0f);
    float bevelCurve = bevelBand * bevelBand * (1.0f - 0.55f * sharpLine);
    float dispPhase = dot(outDir, float2(0.82f, -0.57f));
    float dispStrength = dispersion * (0.13f + 0.24f * clamp(lift, 0.0f, 1.0f)) * bevelCurve;

    float3 prismTint = float3(
        max(0.0f, dispPhase) * 1.15f + 0.15f,
        (1.0f - abs(dispPhase)) * 0.75f + 0.20f,
        max(0.0f, -dispPhase) * 1.25f + 0.18f
    );
    float3 prismLight = prismTint * dispStrength;

    // 3. 底部微暗内折射阴影（赋予厚玻璃体块感）
    float bottomShade = max(0.0f, outDir.y) * exp(-distIn / 5.5f) * (isDark > 0.5f ? 0.14f : 0.07f);

    // 4. 指尖动态焦散高光（按压或拖拽时点亮）
    float caustic = 0.0f;
    if (lift > 0.01f) {
        float2 touchPos = float2(touchNorm.x * size.x, touchNorm.y * size.y);
        float dTouch = length(position - touchPos);
        float touchRadius = max(size.x, size.y) * 0.72f;
        float falloff = clamp(1.0f - dTouch / max(touchRadius, 1.0f), 0.0f, 1.0f);
        caustic = falloff * falloff * clamp(lift, 0.0f, 1.0f) * (isDark > 0.5f ? 0.28f : 0.44f);
    }

    // 合并亮面与暗影（严格预乘 Alpha 输出）
    float3 lightRGB = float3(1.0f) * (specular + caustic) + prismLight;
    float lightAlpha = clamp(specular + caustic + dispStrength * 0.75f, 0.0f, 0.92f);

    float3 outRGB = lightRGB;
    float outAlpha = lightAlpha;
    if (bottomShade > lightAlpha * 0.45f) {
        float darkAmt = bottomShade * (1.0f - clamp(specular * 1.6f, 0.0f, 1.0f));
        outAlpha = clamp(outAlpha + darkAmt, 0.0f, 0.92f);
    }

    outAlpha *= insideMask;
    float3 premul = clamp(outRGB * insideMask, 0.0f, 1.0f);
    return half4(half3(premul), half(outAlpha));
}

/// Glisse 真实 7-Tap 光谱色散 + 连续穹顶（Dome）背景折射透镜着色器（配合 `.layerEffect` 使用）：
/// 1:1 移植 Glisse WebGL2 着色器核心公式：
/// - 穹顶偏移：x = clamp(-edge / depth, 0, 1)，pull = bend * (1 - sqrt((2 - x) * x))
/// - 中心放大：base = center + (pos - center) / zoom - outDir * pull
/// - 7-Tap 光谱色散采样（红/绿/蓝按 Glisse 精确权重分离合成）+ Rec.709 饱和度增强 + 45° 双光源玻璃高光。
[[stitchable]] half4 glisseLensRefract(
    float2 position,
    SwiftUI::Layer layer,
    float2 size,
    float2 lensCenter,
    float2 lensHalfSize,
    float lensRadius,
    float depth,
    float bend,
    float dispersion,
    float zoom,
    float isDark,
    float rimShine,
    float lift
) {
    float2 p = position - lensCenter;
    float edge = glisseRoundedBoxSDF(p, lensHalfSize, lensRadius);

    // 透镜外部保留原始背景（并在外缘下方加柔和接触投影）
    if (edge > 0.6f) {
        half4 bg = layer.sample(position);
        float shadowDist = glisseRoundedBoxSDF(p - float2(0.0f, 5.0f + 4.0f * lift), lensHalfSize, lensRadius);
        float shadowSoft = exp(-max(0.0f, shadowDist) / (10.0f + 6.0f * lift)) * (isDark > 0.5f ? 0.34f : 0.18f);
        half3 darkened = bg.rgb * half(1.0f - shadowSoft * smoothstep(0.0f, 2.0f, edge));
        return half4(darkened, bg.a);
    }

    float2 outDir = glisseRoundedBoxNormal(p, lensHalfSize, lensRadius);
    float minDim = min(lensHalfSize.x, lensHalfSize.y) * 2.0f;
    float depthPx = max(6.0f, depth * minDim * 0.5f);
    float bendPx = bend * min(24.0f, minDim * 0.24f);
    float effectiveZoom = max(0.55f, zoom + 0.14f * lift);

    // Glisse Dome 折射剖面
    float x = clamp(-edge / depthPx, 0.0f, 1.0f);
    float dome = 1.0f - sqrt(max(0.0f, (2.0f - x) * x));
    float pull = bendPx * dome;

    float2 baseCoord = lensCenter + p / effectiveZoom - outDir * pull;
    float2 spread = outDir * pull * (0.22f * dispersion);

    // 7-Tap 光谱色散采样（精确对齐 Glisse GLSL 300 es 权重）
    half4 s0 = layer.sample(clamp(baseCoord - spread, float2(0.0f), size));
    half4 s1 = layer.sample(clamp(baseCoord - spread * 0.6667f, float2(0.0f), size));
    half4 s2 = layer.sample(clamp(baseCoord - spread * 0.3333f, float2(0.0f), size));
    half4 s3 = layer.sample(clamp(baseCoord, float2(0.0f), size));
    half4 s4 = layer.sample(clamp(baseCoord + spread * 0.3333f, float2(0.0f), size));
    half4 s5 = layer.sample(clamp(baseCoord + spread * 0.6667f, float2(0.0f), size));
    half4 s6 = layer.sample(clamp(baseCoord + spread, float2(0.0f), size));

    float r = (float(s0.r) + float(s1.r) * 0.6667f + float(s2.r) * 0.3333f) * 0.5f;
    float g = (float(s1.g) * 0.3333f + float(s2.g) * 0.6667f + float(s3.g) + float(s4.g) * 0.6667f + float(s5.g) * 0.3333f) / 3.0f;
    float b = (float(s4.b) * 0.3333f + float(s5.b) * 0.6667f + float(s6.b)) * 0.5f;
    float3 rgb = float3(r, g, b);

    // 增益与 Rec.709 饱和度增强（Glisse saturate=1.55）
    float gain = isDark > 0.5f ? 1.08f : 1.03f;
    rgb = clamp(rgb * gain, 0.0f, 1.0f);
    float luma = dot(rgb, float3(0.2126f, 0.7152f, 0.0722f));
    rgb = clamp(mix(float3(luma), rgb, 1.55f), 0.0f, 1.0f);

    // 轻透玻璃微着色
    float3 glassTint = isDark > 0.5f ? float3(0.16f, 0.17f, 0.21f) : float3(1.0f, 1.0f, 1.0f);
    float tintOpacity = isDark > 0.5f ? 0.14f : 0.16f;
    rgb = mix(rgb, glassTint, tintOpacity);

    // 45° 双光源菲涅尔亮边 + 内部泛光
    float keyLight = max(0.0f, dot(outDir, float2(-0.70710678f, -0.70710678f)));
    float fillLight = max(0.0f, dot(outDir, float2(0.70710678f, 0.70710678f)));
    float distIn = max(0.0f, -edge);
    float sharpLine = clamp(1.0f - distIn / 1.8f, 0.0f, 1.0f);
    float innerGlow = clamp(1.0f - distIn / max(5.0f, minDim * 0.12f), 0.0f, 1.0f);
    float lit = rimShine * (1.0f + 0.32f * lift)
              * (0.30f + 0.70f * max(keyLight, 0.62f * fillLight))
              * max(sharpLine * sharpLine, 0.45f * innerGlow * innerGlow);

    // 透镜顶部温柔高光弧
    float topSheen = exp(-distIn / 6.0f) * max(0.0f, -outDir.y) * 0.22f;
    rgb = clamp(rgb + float3(lit + topSheen), 0.0f, 1.0f);

    // 边缘与背景的 1px 平滑混合（抗锯齿）
    float aa = smoothstep(-0.6f, 0.6f, edge);
    if (aa > 0.001f) {
        half4 rawBg = layer.sample(position);
        rgb = mix(rgb, float3(rawBg.rgb), aa);
    }

    return half4(half3(rgb), 1.0h);
}
