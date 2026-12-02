package dev.openmausbot.android.ui.components

import android.util.LruCache
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.ContentCopy
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.openmausbot.android.core.text.MarkdownBlock
import dev.openmausbot.android.core.text.MarkdownBlockParser
import dev.openmausbot.android.ui.theme.LocalGrokColors
import dev.openmausbot.android.ui.theme.grokLiquidInteractive
import kotlinx.coroutines.delay

/**
 * 进程级 Markdown 块与行内富文本 LRU 缓存（滚出 LazyColumn 回收再滑回时 0.01ms 命中，消除主线程重复扫描卡顿）。
 */
private object MarkdownRenderCache {
    private val blockCache = LruCache<String, List<MarkdownBlock>>(320)
    private val inlineCache = LruCache<String, AnnotatedString>(1200)

    fun blocks(text: String): List<MarkdownBlock> {
        blockCache.get(text)?.let { return it }
        val parsed = MarkdownBlockParser.parse(text)
        blockCache.put(text, parsed)
        return parsed
    }

    fun inline(source: String, accentColor: Color, inlineCodeBg: Color): AnnotatedString {
        if (!source.contains('`') && !source.contains('*') && !source.contains('[')) {
            return AnnotatedString(source)
        }
        val key = "${accentColor.value}_${inlineCodeBg.value}_$source"
        inlineCache.get(key)?.let { return it }
        val built = parseInlineMarkdownRaw(source, accentColor, inlineCodeBg)
        inlineCache.put(key, built)
        return built
    }
}

/**
 * 纯原生 Compose Markdown 渲染组件：支持标题、富文本行内样式（粗体/斜体/行内代码/链接高亮）、
 * 可横向滚动一键复制代码块、GFM 表格、引用块、列表与分割线。
 */
@Composable
fun MarkdownContent(
    text: String,
    isUser: Boolean,
    modifier: Modifier = Modifier,
) {
    val c = LocalGrokColors.current
    val blocks = remember(text) { MarkdownRenderCache.blocks(text) }
    val textColor = if (isUser) c.userBubbleText else c.primaryInk
    val codeBg = if (isUser) Color.White.copy(alpha = 0.16f) else c.raisedSurface

    Column(
        modifier = modifier,
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        for (block in blocks) {
            when (block) {
                is MarkdownBlock.Heading -> {
                    val fontSize = when (block.level) {
                        1 -> 19.sp
                        2 -> 17.5.sp
                        3 -> 16.5.sp
                        else -> 15.5.sp
                    }
                    Text(
                        text = parseInlineMarkdown(block.text, c.accent, codeBg),
                        fontSize = fontSize,
                        fontWeight = FontWeight.SemiBold,
                        color = textColor,
                        lineHeight = fontSize * 1.35f,
                        modifier = Modifier.padding(top = if (block.level <= 2) 3.dp else 1.dp),
                    )
                }

                is MarkdownBlock.Paragraph -> {
                    Text(
                        text = parseInlineMarkdown(block.text, c.accent, codeBg),
                        fontSize = 15.5.sp,
                        lineHeight = 22.5.sp,
                        color = textColor,
                    )
                }

                is MarkdownBlock.CodeBlock -> {
                    CodeBlockCard(language = block.language, code = block.code)
                }

                is MarkdownBlock.Quote -> {
                    Row(
                        modifier = Modifier
                            .height(IntrinsicSize.Min)
                            .padding(vertical = 2.dp),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        Box(
                            modifier = Modifier
                                .width(3.dp)
                                .fillMaxHeight()
                                .clip(CircleShape)
                                .background(c.accent.copy(alpha = 0.55f)),
                        )
                        Text(
                            text = parseInlineMarkdown(block.text, c.accent, codeBg),
                            fontSize = 14.5.sp,
                            lineHeight = 20.5.sp,
                            color = if (isUser) Color.White.copy(alpha = 0.85f) else c.secondaryInk,
                        )
                    }
                }

                is MarkdownBlock.ListBlock -> {
                    Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
                        block.items.forEachIndexed { index, item ->
                            Row(
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                                verticalAlignment = Alignment.Top,
                            ) {
                                Text(
                                    text = if (block.ordered) "${index + 1}." else "•",
                                    fontSize = 15.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = if (isUser) Color.White.copy(alpha = 0.75f) else c.secondaryInk,
                                    modifier = Modifier.widthIn(min = if (block.ordered) 18.dp else 10.dp),
                                )
                                Text(
                                    text = parseInlineMarkdown(item, c.accent, codeBg),
                                    fontSize = 15.5.sp,
                                    lineHeight = 22.sp,
                                    color = textColor,
                                    modifier = Modifier.weight(1f, fill = false),
                                )
                            }
                        }
                    }
                }

                is MarkdownBlock.Table -> {
                    val hScroll = rememberScrollState()
                    Box(
                        modifier = Modifier
                            .horizontalScroll(hScroll)
                            .clip(RoundedCornerShape(10.dp))
                            .border(0.75.dp, c.hairline, RoundedCornerShape(10.dp)),
                    ) {
                        Column {
                            Row(modifier = Modifier.background(c.raisedSurface)) {
                                for (header in block.headers) {
                                    Text(
                                        text = parseInlineMarkdown(header, c.accent, codeBg),
                                        fontSize = 13.5.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        color = c.primaryInk,
                                        modifier = Modifier
                                            .widthIn(min = 88.dp)
                                            .padding(horizontal = 10.dp, vertical = 7.dp),
                                    )
                                }
                            }
                            block.rows.forEachIndexed { rIdx, row ->
                                HorizontalDivider(thickness = 0.5.dp, color = c.hairline)
                                Row(
                                    modifier = Modifier.background(
                                        if (rIdx % 2 == 0) Color.Transparent else c.raisedSurface.copy(alpha = 0.45f)
                                    ),
                                ) {
                                    for (cell in row) {
                                        Text(
                                            text = parseInlineMarkdown(cell, c.accent, codeBg),
                                            fontSize = 13.5.sp,
                                            color = c.primaryInk,
                                            modifier = Modifier
                                                .widthIn(min = 88.dp)
                                                .padding(horizontal = 10.dp, vertical = 6.dp),
                                        )
                                    }
                                }
                            }
                        }
                    }
                }

                is MarkdownBlock.Divider -> {
                    HorizontalDivider(thickness = 0.6.dp, color = c.hairline)
                }
            }
        }
    }
}

@Composable
private fun CodeBlockCard(language: String?, code: String) {
    val c = LocalGrokColors.current
    val clipboard = LocalClipboardManager.current
    var copied by remember { mutableStateOf(false) }

    LaunchedEffect(copied) {
        if (copied) {
            delay(1500L)
            copied = false
        }
    }

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            .background(Color(0xFF11141B))
            .border(
                0.75.dp,
                Color.White.copy(alpha = if (c.isDark) 0.12f else 0.08f),
                RoundedCornerShape(12.dp),
            ),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .background(Color.White.copy(alpha = 0.06f))
                .padding(horizontal = 12.dp, vertical = 7.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = language?.takeIf { it.isNotBlank() } ?: "代码",
                fontSize = 11.5.sp,
                fontFamily = FontFamily.Monospace,
                fontWeight = FontWeight.Medium,
                color = Color.White.copy(alpha = 0.65f),
            )
            Spacer(modifier = Modifier.weight(1f))
            Row(
                modifier = Modifier
                    .grokLiquidInteractive(freeDrag = false) {
                        clipboard.setText(AnnotatedString(code))
                        copied = true
                    }
                    .clip(RoundedCornerShape(6.dp))
                    .padding(horizontal = 6.dp, vertical = 3.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                Icon(
                    imageVector = if (copied) Icons.Rounded.Check else Icons.Rounded.ContentCopy,
                    contentDescription = "复制代码",
                    tint = if (copied) Color(0xFF22C55E) else Color.White.copy(alpha = 0.8f),
                    modifier = Modifier.size(13.dp),
                )
                Text(
                    text = if (copied) "已复制" else "复制",
                    fontSize = 11.5.sp,
                    fontWeight = FontWeight.Medium,
                    color = if (copied) Color(0xFF22C55E) else Color.White.copy(alpha = 0.8f),
                )
            }
        }
        SelectionContainer {
            Text(
                text = code,
                fontSize = 13.sp,
                fontFamily = FontFamily.Monospace,
                color = Color(0xFFE6EDF3),
                lineHeight = 19.sp,
                modifier = Modifier
                    .horizontalScroll(rememberScrollState())
                    .padding(12.dp),
            )
        }
    }
}

private fun parseInlineMarkdown(source: String, accentColor: Color, inlineCodeBg: Color): AnnotatedString =
    MarkdownRenderCache.inline(source, accentColor, inlineCodeBg)

private fun parseInlineMarkdownRaw(source: String, accentColor: Color, inlineCodeBg: Color): AnnotatedString =
    buildAnnotatedString {
        var i = 0
        val n = source.length
        while (i < n) {
            // 行内代码 `...`
            if (source[i] == '`') {
                val end = source.indexOf('`', i + 1)
                if (end > i + 1) {
                    withStyle(
                        SpanStyle(
                            fontFamily = FontFamily.Monospace,
                            background = inlineCodeBg,
                            fontSize = 13.5.sp,
                        )
                    ) {
                        append(" ${source.substring(i + 1, end)} ")
                    }
                    i = end + 1
                    continue
                }
            }
            // 加粗 **...**
            if (i + 1 < n && source[i] == '*' && source[i + 1] == '*') {
                val end = source.indexOf("**", i + 2)
                if (end > i + 2) {
                    withStyle(SpanStyle(fontWeight = FontWeight.SemiBold)) {
                        append(source.substring(i + 2, end))
                    }
                    i = end + 2
                    continue
                }
            }
            // 斜体 *...*
            if (source[i] == '*') {
                val end = source.indexOf('*', i + 1)
                if (end > i + 1 && source[i + 1] != ' ') {
                    withStyle(SpanStyle(fontStyle = FontStyle.Italic)) {
                        append(source.substring(i + 1, end))
                    }
                    i = end + 1
                    continue
                }
            }
            // Markdown 链接 [text](url)
            if (source[i] == '[') {
                val closeBracket = source.indexOf(']', i + 1)
                if (closeBracket > i + 1 && closeBracket + 1 < n && source[closeBracket + 1] == '(') {
                    val closeParen = source.indexOf(')', closeBracket + 2)
                    if (closeParen > closeBracket + 2) {
                        val label = source.substring(i + 1, closeBracket)
                        withStyle(SpanStyle(color = accentColor, fontWeight = FontWeight.Medium)) {
                            append(label)
                        }
                        i = closeParen + 1
                        continue
                    }
                }
            }
            append(source[i])
            i++
        }
    }
