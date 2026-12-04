package dev.openmausbot.android.ui.theme

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import dev.openmausbot.android.core.models.MausColor
import dev.openmausbot.android.state.AppAppearance

data class GrokColors(
    val isDark: Boolean,
    val appBackground: Color,
    val panelBackground: Color,
    val cardSurface: Color,
    val raisedSurface: Color,
    val composerSurface: Color,
    val userBubble: Color,
    val userBubbleText: Color,
    val primaryInk: Color,
    val secondaryInk: Color,
    val tertiaryInk: Color,
    val hairline: Color,
    val glassSurface: Color,
    val glassBorder: Color,
    val accent: Color = Color(0xFF1084FE),
    val starGold: Color = Color(0xFFF59E0B),
    val success: Color = Color(0xFF22C55E),
    val warning: Color = Color(0xFFF97316),
    val danger: Color = Color(0xFFEF4444),
)

private val DaylightColors = GrokColors(
    isDark = false,
    appBackground = Color(0xFFFFFFFF),
    panelBackground = Color(0xFFF5F6F8),
    cardSurface = Color(0xFFF2F2F4),
    raisedSurface = Color(0xFFECEEF2),
    composerSurface = Color(0xFFFFFFFF),
    userBubble = Color(0xFF111318),
    userBubbleText = Color(0xFFFFFFFF),
    primaryInk = Color(0xFF111318),
    secondaryInk = Color(0x9E111318),
    tertiaryInk = Color(0x73111318),
    hairline = Color(0x170F172A),
    glassSurface = Color(0xF0FFFFFF),
    glassBorder = Color(0x12000000),
)

private val MidnightColors = GrokColors(
    isDark = true,
    appBackground = Color(0xFF0F1014),
    panelBackground = Color(0xFF0A0B0E),
    cardSurface = Color(0xFF1C1E26),
    raisedSurface = Color(0xFF22252F),
    composerSurface = Color(0xFF171920),
    userBubble = Color(0xFF262A36),
    userBubbleText = Color(0xFFFFFFFF),
    primaryInk = Color(0xFFF3F5F8),
    secondaryInk = Color(0xA8F3F5F8),
    tertiaryInk = Color(0x7AF3F5F8),
    hairline = Color(0x1CFFFFFF),
    glassSurface = Color(0xE81A1C24),
    glassBorder = Color(0x24FFFFFF),
)

val LocalGrokColors = staticCompositionLocalOf { DaylightColors }

object GrokPalette {
    val Accent = Color(0xFF1084FE)

    fun parseHex(hex: String?): Color? {
        if (hex.isNullOrBlank()) return null
        val cleaned = hex.trim().removePrefix("#")
        if (cleaned.length != 6) return null
        val rgb = cleaned.toLongOrNull(16) ?: return null
        return Color(0xFF000000L or rgb)
    }

    fun colorFor(maus: MausColor, customHex: String? = null): Color {
        parseHex(customHex)?.let { return it }
        return when (maus) {
            MausColor.GREEN -> Color(0xFF22C55E)
            MausColor.BLUE -> Color(0xFF3B82F6)
            MausColor.RED -> Color(0xFFEF4444)
            MausColor.ORANGE -> Color(0xFFF97316)
            MausColor.PURPLE -> Color(0xFF8B5CF6)
            MausColor.CYAN -> Color(0xFF06B6D4)
            MausColor.PINK -> Color(0xFFEC4899)
            MausColor.YELLOW -> Color(0xFFEAB308)
            MausColor.TEAL -> Color(0xFF14B8A6)
            MausColor.CORAL -> Color(0xFFFB7185)
            MausColor.SILVER -> Color(0xFF94A3B8)
            MausColor.CHROME -> Color(0xFF64748B)
            MausColor.UNKNOWN -> Color(0xFF3B82F6)
        }
    }
}

@Composable
fun Modifier.grokFloatingGlass(
    shape: Shape,
    elevation: Dp = 8.dp,
    variant: GlisseGlassVariant = GlisseGlassVariant.STANDARD,
): Modifier {
    val c = LocalGrokColors.current
    val rimShine = when (variant) {
        GlisseGlassVariant.CLEAR -> if (c.isDark) 0.44f else 0.64f
        GlisseGlassVariant.STANDARD -> if (c.isDark) 0.36f else 0.56f
        GlisseGlassVariant.REGULAR -> if (c.isDark) 0.28f else 0.48f
    }
    val dispersion = when (variant) {
        GlisseGlassVariant.CLEAR -> 1.15f
        GlisseGlassVariant.STANDARD -> 0.90f
        GlisseGlassVariant.REGULAR -> 0.65f
    }
    val topBg = when (variant) {
        GlisseGlassVariant.CLEAR -> if (c.isDark) Color(0x452A2E3B) else Color(0x66FFFFFF)
        GlisseGlassVariant.STANDARD -> if (c.isDark) Color(0xC2242731) else Color(0xD8FFFFFF)
        GlisseGlassVariant.REGULAR -> if (c.isDark) Color(0xDC22252F) else Color(0xEAFFFFFF)
    }
    val bottomBg = when (variant) {
        GlisseGlassVariant.CLEAR -> if (c.isDark) Color(0x2E1A1D26) else Color(0x44FFFFFF)
        GlisseGlassVariant.STANDARD -> if (c.isDark) Color(0xB4191C24) else Color(0xC4F7F9FC)
        GlisseGlassVariant.REGULAR -> if (c.isDark) Color(0xD0171A22) else Color(0xDCF2F4F8)
    }
    return this
        .shadow(
            elevation = elevation,
            shape = shape,
            ambientColor = Color.Black.copy(alpha = if (c.isDark) 0.50f else 0.16f),
            spotColor = Color.Black.copy(alpha = if (c.isDark) 0.50f else 0.16f),
        )
        .clip(shape)
        .background(
            brush = androidx.compose.ui.graphics.Brush.linearGradient(
                colors = listOf(topBg, bottomBg),
            ),
            shape = shape,
        )
        .glisseOpticalRimOverlay(
            rimShine = rimShine,
            dispersion = dispersion,
            lift = 0f,
        )
        .border(
            width = 0.75.dp,
            brush = androidx.compose.ui.graphics.Brush.linearGradient(
                colors = listOf(
                    if (c.isDark) Color.White.copy(alpha = 0.36f) else Color.White.copy(alpha = 0.92f),
                    c.glassBorder,
                    if (c.isDark) Color.White.copy(alpha = 0.18f) else Color.White.copy(alpha = 0.44f),
                ),
            ),
            shape = shape,
        )
}

@Composable
fun OpenMausBotTheme(
    appearance: AppAppearance,
    content: @Composable () -> Unit,
) {
    val dark = when (appearance) {
        AppAppearance.SYSTEM -> isSystemInDarkTheme()
        AppAppearance.DAYLIGHT -> false
        AppAppearance.MIDNIGHT -> true
    }
    val grokColors = if (dark) MidnightColors else DaylightColors
    val m3Scheme = if (dark) {
        darkColorScheme(
            primary = grokColors.accent,
            background = grokColors.appBackground,
            surface = grokColors.cardSurface,
            onPrimary = Color.White,
            onBackground = grokColors.primaryInk,
            onSurface = grokColors.primaryInk,
        )
    } else {
        lightColorScheme(
            primary = grokColors.accent,
            background = grokColors.appBackground,
            surface = grokColors.cardSurface,
            onPrimary = Color.White,
            onBackground = grokColors.primaryInk,
            onSurface = grokColors.primaryInk,
        )
    }

    CompositionLocalProvider(LocalGrokColors provides grokColors) {
        MaterialTheme(
            colorScheme = m3Scheme,
            content = content,
        )
    }
}
