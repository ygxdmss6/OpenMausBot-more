package dev.openmausbot.android.core.text

sealed interface MarkdownBlock {
    val id: Int

    data class Heading(override val id: Int, val level: Int, val text: String) : MarkdownBlock
    data class Paragraph(override val id: Int, val text: String) : MarkdownBlock
    data class CodeBlock(override val id: Int, val language: String?, val code: String) : MarkdownBlock
    data class Quote(override val id: Int, val text: String) : MarkdownBlock
    data class ListBlock(override val id: Int, val ordered: Boolean, val items: List<String>) : MarkdownBlock
    data class Table(override val id: Int, val headers: List<String>, val rows: List<List<String>>) : MarkdownBlock
    data class Divider(override val id: Int) : MarkdownBlock
}

object MarkdownBlockParser {
    fun parse(raw: String): List<MarkdownBlock> {
        val lines = raw.replace("\r\n", "\n").split('\n')
        val blocks = mutableListOf<MarkdownBlock>()
        var nextId = 0
        var i = 0
        fun makeId(): Int = nextId++

        while (i < lines.size) {
            val line = lines[i]
            val trimmed = line.trim()

            if (trimmed.isEmpty()) {
                i++
                continue
            }

            // 围栏代码块
            if (trimmed.startsWith("```")) {
                val lang = trimmed.removePrefix("```").trim().takeIf { it.isNotEmpty() }
                i++
                val codeLines = mutableListOf<String>()
                while (i < lines.size) {
                    if (lines[i].trim().startsWith("```")) {
                        i++
                        break
                    }
                    codeLines.add(lines[i])
                    i++
                }
                blocks.add(MarkdownBlock.CodeBlock(makeId(), lang, codeLines.joinToString("\n")))
                continue
            }

            // 分割线
            if (trimmed == "---" || trimmed == "***" || trimmed == "___") {
                blocks.add(MarkdownBlock.Divider(makeId()))
                i++
                continue
            }

            // 标题
            val heading = parseHeading(trimmed)
            if (heading != null) {
                blocks.add(MarkdownBlock.Heading(makeId(), heading.first, heading.second))
                i++
                continue
            }

            // GFM 表格
            if (trimmed.contains('|') && i + 1 < lines.size && isTableSeparator(lines[i + 1])) {
                val headers = splitTableCells(trimmed)
                i += 2
                val rows = mutableListOf<List<String>>()
                while (i < lines.size) {
                    val rowLine = lines[i].trim()
                    if (rowLine.isEmpty() || !rowLine.contains('|')) break
                    rows.add(splitTableCells(rowLine))
                    i++
                }
                blocks.add(MarkdownBlock.Table(makeId(), headers, rows))
                continue
            }

            // 引用块
            if (trimmed.startsWith(">")) {
                val quoteLines = mutableListOf<String>()
                while (i < lines.size) {
                    val cur = lines[i].trim()
                    if (!cur.startsWith(">")) break
                    quoteLines.add(cur.removePrefix(">").trim())
                    i++
                }
                blocks.add(MarkdownBlock.Quote(makeId(), quoteLines.joinToString("\n")))
                continue
            }

            // 列表
            val firstList = parseListItem(trimmed)
            if (firstList != null) {
                val (ordered, firstText) = firstList
                val items = mutableListOf(firstText)
                i++
                while (i < lines.size) {
                    val next = parseListItem(lines[i].trim()) ?: break
                    if (next.first != ordered) break
                    items.add(next.second)
                    i++
                }
                blocks.add(MarkdownBlock.ListBlock(makeId(), ordered, items))
                continue
            }

            // 段落
            val paraLines = mutableListOf(line)
            i++
            while (i < lines.size) {
                val nextLine = lines[i]
                val nextTrimmed = nextLine.trim()
                if (nextTrimmed.isEmpty() ||
                    nextTrimmed.startsWith("```") ||
                    nextTrimmed.startsWith(">") ||
                    nextTrimmed == "---" ||
                    nextTrimmed == "***" ||
                    nextTrimmed == "___" ||
                    parseHeading(nextTrimmed) != null ||
                    parseListItem(nextTrimmed) != null ||
                    (nextTrimmed.contains('|') && i + 1 < lines.size && isTableSeparator(lines[i + 1]))
                ) {
                    break
                }
                paraLines.add(nextLine)
                i++
            }
            blocks.add(MarkdownBlock.Paragraph(makeId(), paraLines.joinToString("\n")))
        }
        return blocks
    }

    private fun parseHeading(trimmed: String): Pair<Int, String>? {
        var hashes = 0
        for (ch in trimmed) {
            if (ch == '#') hashes++ else break
        }
        if (hashes !in 1..6) return null
        val rest = trimmed.substring(hashes)
        if (!rest.startsWith(" ")) return null
        return hashes to rest.substring(1).trim()
    }

    private fun parseListItem(trimmed: String): Pair<Boolean, String>? {
        if (trimmed.startsWith("- ") || trimmed.startsWith("* ") || trimmed.startsWith("• ")) {
            return false to trimmed.substring(2)
        }
        val dot = trimmed.indexOf('.')
        if (dot > 0 && dot + 1 < trimmed.length && trimmed[dot + 1] == ' ') {
            val prefix = trimmed.substring(0, dot)
            if (prefix.all(Char::isDigit)) {
                return true to trimmed.substring(dot + 2)
            }
        }
        return null
    }

    private fun isTableSeparator(line: String): Boolean {
        val trimmed = line.trim()
        if (!trimmed.contains('-') || !trimmed.contains('|')) return false
        val cells = splitTableCells(trimmed)
        if (cells.isEmpty()) return false
        return cells.all { cell ->
            val s = cell.trim()
            s.isNotEmpty() && s.all { it == '-' || it == ':' }
        }
    }

    private fun splitTableCells(line: String): List<String> {
        var s = line.trim()
        if (s.startsWith("|")) s = s.substring(1)
        if (s.endsWith("|")) s = s.dropLast(1)
        return s.split('|').map { it.trim() }
    }
}
