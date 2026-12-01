package dev.openmausbot.android.core.pairing

import dev.openmausbot.android.core.models.WireJson
import kotlinx.serialization.Serializable
import java.net.URI
import java.net.URLDecoder
import java.nio.charset.StandardCharsets
import java.util.Base64

@Serializable
data class CompanionEndpoint(
    val url: String,
    val kind: String,
    val priority: Int,
)

data class PairingInvite(
    val primaryBaseUrl: String,
    val fallbackBaseUrls: List<String> = emptyList(),
    val token: String,
    val code: String? = null,
    val name: String? = null,
) {
    val allCandidateUrls: List<String>
        get() {
            val seen = LinkedHashSet<String>()
            val out = mutableListOf<String>()
            for (u in listOf(primaryBaseUrl) + fallbackBaseUrls) {
                val cleaned = u.trimEnd('/')
                if (cleaned.isNotEmpty() && seen.add(cleaned.lowercase())) {
                    out.add(cleaned)
                }
            }
            return out
        }

    companion object {
        /** 兼容 `openmausbot://pair?...` 二维码与 `https://host/pair#code=XXXX-XXXX-XXXX` 配对链接。 */
        fun parse(raw: String): PairingInvite? {
            val trimmed = raw.trim()
            if (trimmed.isEmpty()) return null
            val uri = runCatching { URI(trimmed) }.getOrNull() ?: return null
            val scheme = uri.scheme?.lowercase() ?: return null

            if (scheme == "http" || scheme == "https") {
                val fragment = uri.rawFragment ?: return null
                val baseUrl = normalizeServerUrl(trimmed) ?: return null
                val fragMap = parseQueryParams(fragment)
                val rawCode = fragMap["code"]?.trim()
                if (rawCode != null && rawCode.length >= 12) {
                    return PairingInvite(
                        primaryBaseUrl = baseUrl,
                        fallbackBaseUrls = emptyList(),
                        token = rawCode,
                        code = rawCode,
                        name = uri.host,
                    )
                }
                return null
            }

            if (scheme != "openmausbot" || !uri.host.equals("pair", ignoreCase = true)) {
                return null
            }

            val query = parseQueryParams(uri.rawQuery.orEmpty())
            val rawAddress = query["address"] ?: return null
            val token = query["token"] ?: return null
            if (!isValidPairingToken(token)) return null
            val primaryUrl = normalizeServerUrl(rawAddress) ?: return null

            val fallbacks = mutableListOf<String>()
            query["endpoints"]?.let { encoded ->
                decodeBase64Url(encoded)?.let { bytes ->
                    val decoded = runCatching {
                        WireJson.decodeFromString<List<CompanionEndpoint>>(String(bytes, StandardCharsets.UTF_8))
                    }.getOrNull()
                    decoded?.sortedBy { it.priority }?.forEach { ep ->
                        normalizeServerUrl(ep.url)?.let { fallbacks.add(it) }
                    }
                }
            }

            query["hosts"]?.let { hosts ->
                val primaryPort = runCatching { URI(primaryUrl).port }.getOrDefault(-1)
                hosts.split(",").map { it.trim() }.filter { it.isNotEmpty() }.forEach { host ->
                    val candidate = if (primaryPort > 0) "http://$host:$primaryPort" else "http://$host"
                    normalizeServerUrl(candidate)?.let { fallbacks.add(it) }
                }
            }

            val code = query["code"]?.takeIf { it.length == 6 && it.all(Char::isDigit) }
            val name = query["name"]?.trim()?.takeIf { it.isNotEmpty() }

            return PairingInvite(
                primaryBaseUrl = primaryUrl,
                fallbackBaseUrls = fallbacks,
                token = token,
                code = code,
                name = name,
            )
        }

        /** 将用户手动输入的域名/局域网 IP 归一化为合法 Base URL（无尾部路径与斜杠）。 */
        fun normalizeServerUrl(raw: String): String? {
            val trimmed = raw.trim()
            if (trimmed.isEmpty()) return null
            val withScheme = if (trimmed.startsWith("http://", ignoreCase = true) ||
                trimmed.startsWith("https://", ignoreCase = true)
            ) {
                trimmed
            } else {
                val hostPart = trimmed.substringBefore('/')
                val looksLocal = hostPart.contains(":") ||
                    hostPart.startsWith("10.") ||
                    hostPart.startsWith("192.168.") ||
                    hostPart.startsWith("100.") ||
                    hostPart.startsWith("127.") ||
                    hostPart.endsWith(".local", ignoreCase = true)
                (if (looksLocal) "http://" else "https://") + trimmed
            }

            val uri = runCatching { URI(withScheme) }.getOrNull() ?: return null
            val scheme = uri.scheme?.lowercase() ?: return null
            if (scheme != "http" && scheme != "https") return null
            val host = uri.host?.takeIf { it.isNotEmpty() } ?: return null
            if (uri.userInfo != null) return null

            val portPart = if (uri.port > 0) ":${uri.port}" else ""
            return "$scheme://$host$portPart"
        }

        private fun isValidPairingToken(token: String): Boolean {
            if (!token.startsWith("omb_pair_") || token.length != 52) return false
            return token.all { it.isLetterOrDigit() || it == '_' || it == '-' }
        }

        private fun parseQueryParams(raw: String): Map<String, String> {
            if (raw.isEmpty()) return emptyMap()
            val out = LinkedHashMap<String, String>()
            for (part in raw.split('&')) {
                if (part.isEmpty()) continue
                val idx = part.indexOf('=')
                if (idx <= 0) continue
                val key = decodeComponent(part.substring(0, idx))
                val value = decodeComponent(part.substring(idx + 1))
                out[key] = value
            }
            return out
        }

        private fun decodeComponent(s: String): String =
            runCatching { URLDecoder.decode(s, StandardCharsets.UTF_8.name()) }.getOrDefault(s)

        private fun decodeBase64Url(input: String): ByteArray? = runCatching {
            Base64.getUrlDecoder().decode(input)
        }.getOrNull()
    }
}
