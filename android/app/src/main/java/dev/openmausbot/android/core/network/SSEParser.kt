package dev.openmausbot.android.core.network

import java.nio.charset.StandardCharsets

data class SSEMessage(
    val id: String? = null,
    val event: String? = null,
    val data: String,
)

/**
 * 增量式 SSE（Server-Sent Events）行解析器，严格以空行作为事件边界，
 * 支持任意 TCP 拆包、粘包、多行 `data:` 与 `:` 心跳注释。
 */
class SSELineParser {
    private var currentId: String? = null
    private var currentEvent: String? = null
    private val dataLines = mutableListOf<String>()

    fun feedLine(rawLine: String): SSEMessage? {
        val line = if (rawLine.endsWith("\r")) rawLine.dropLast(1) else rawLine
        if (line.isEmpty()) {
            val ev = currentEvent
            currentEvent = null
            if (dataLines.isEmpty()) return null
            val payload = dataLines.joinToString("\n")
            dataLines.clear()
            return SSEMessage(id = currentId, event = ev, data = payload)
        }

        if (line.startsWith(":")) {
            return null
        }

        val colon = line.indexOf(':')
        val field: String
        val value: String
        if (colon >= 0) {
            field = line.substring(0, colon)
            val rest = line.substring(colon + 1)
            value = if (rest.startsWith(" ")) rest.substring(1) else rest
        } else {
            field = line
            value = ""
        }

        when (field) {
            "data" -> dataLines.add(value)
            "id" -> if (!value.contains('\u0000')) currentId = value
            "event" -> currentEvent = value
        }
        return null
    }
}

/**
 * 逐字节流式 SSE 解码器，确保精确捕获每一个 `\n`（包括空行事件边界），绝不漏帧。
 */
class SSEByteStreamDecoder {
    private val lineBytes = java.io.ByteArrayOutputStream(512)
    private val lineParser = SSELineParser()

    fun feedByte(byte: Int): SSEMessage? {
        if (byte == 0x0A) { // \n
            val line = lineBytes.toString(StandardCharsets.UTF_8.name())
            lineBytes.reset()
            return lineParser.feedLine(line)
        }
        lineBytes.write(byte)
        return null
    }

    fun feed(chunk: ByteArray, length: Int = chunk.size): List<SSEMessage> {
        val out = mutableListOf<SSEMessage>()
        for (i in 0 until length) {
            feedByte(chunk[i].toInt() and 0xFF)?.let(out::add)
        }
        return out
    }
}
