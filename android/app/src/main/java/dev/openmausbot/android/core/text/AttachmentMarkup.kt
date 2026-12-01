package dev.openmausbot.android.core.text

data class ParsedInlineAttachment(
    val kind: String, // "image" | "file"
    val path: String,
    val name: String,
) {
    val id: String get() = "$kind:$path:$name"
}

data class ParsedMessageContent(
    val displayText: String,
    val images: List<ParsedInlineAttachment>,
    val files: List<ParsedInlineAttachment>,
)

object AttachmentMarkup {
    private val tagRegex = Regex("""<attached-(image|file)\s+path="([^"]*)"\s+name="([^"]*)"\s*/>""")

    fun compose(text: String, attachments: List<ParsedInlineAttachment>): String {
        val parts = mutableListOf<String>()
        val trimmed = text.trim()
        if (trimmed.isNotEmpty()) parts.add(trimmed)
        for (item in attachments) {
            val tag = if (item.kind == "image") "attached-image" else "attached-file"
            parts.add("""<$tag path="${escapeAttribute(item.path)}" name="${escapeAttribute(item.name)}" />""")
        }
        return parts.joinToString("\n\n")
    }

    fun split(text: String): ParsedMessageContent {
        if (!text.contains("<attached-")) {
            return ParsedMessageContent(text, emptyList(), emptyList())
        }
        val matches = tagRegex.findAll(text).toList()
        if (matches.isEmpty()) {
            return ParsedMessageContent(text, emptyList(), emptyList())
        }
        val images = mutableListOf<ParsedInlineAttachment>()
        val files = mutableListOf<ParsedInlineAttachment>()
        for (m in matches) {
            val kind = m.groupValues[1]
            val path = decodeAttribute(m.groupValues[2])
            val name = decodeAttribute(m.groupValues[3])
            val item = ParsedInlineAttachment(kind, path, name)
            if (kind == "image") images.add(item) else files.add(item)
        }
        val cleaned = tagRegex.replace(text, "").trim()
        return ParsedMessageContent(cleaned, images, files)
    }

    fun activeMentionQuery(text: String): String? {
        val atIdx = text.lastIndexOf('@')
        if (atIdx < 0) return null
        if (atIdx > 0 && !text[atIdx - 1].isWhitespace()) return null
        val suffix = text.substring(atIdx + 1)
        if (suffix.any(Char::isWhitespace)) return null
        return suffix
    }

    fun replaceActiveMention(text: String, name: String): String {
        val atIdx = text.lastIndexOf('@')
        if (atIdx < 0) return "$text@$name "
        return text.substring(0, atIdx) + "@$name "
    }

    private fun escapeAttribute(value: String): String = value
        .replace("&", "&amp;")
        .replace("\"", "&quot;")
        .replace("<", "&lt;")
        .replace(">", "&gt;")
        .replace("\t", "&#9;")
        .replace("\r", "&#13;")
        .replace("\n", "&#10;")

    private fun decodeAttribute(value: String): String = value
        .replace("&quot;", "\"")
        .replace("&lt;", "<")
        .replace("&gt;", ">")
        .replace("&#9;", "\t")
        .replace("&#13;", "\r")
        .replace("&#10;", "\n")
        .replace("&amp;", "&")
}
