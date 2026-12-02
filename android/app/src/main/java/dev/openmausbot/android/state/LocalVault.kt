package dev.openmausbot.android.state

import android.content.Context
import android.content.SharedPreferences
import dev.openmausbot.android.core.models.ServerProfile
import dev.openmausbot.android.core.models.WireJson
import kotlinx.serialization.encodeToString

/**
 * 轻量本地持久化存储（应用私有目录 MODE_PRIVATE，allowBackup=false，不上传任何云端备份）。
 */
class LocalVault(context: Context) {
    private val prefs: SharedPreferences =
        context.applicationContext.getSharedPreferences("omb_android_vault_v1", Context.MODE_PRIVATE)

    fun loadProfiles(): List<ServerProfile> {
        val raw = prefs.getString(KEY_PROFILES, null) ?: return emptyList()
        return runCatching { WireJson.decodeFromString<List<ServerProfile>>(raw) }.getOrDefault(emptyList())
    }

    fun saveProfiles(profiles: List<ServerProfile>) {
        prefs.edit().putString(KEY_PROFILES, WireJson.encodeToString(profiles)).apply()
    }

    fun loadActiveProfileId(): String? = prefs.getString(KEY_ACTIVE_PROFILE, null)

    fun saveActiveProfileId(id: String?) {
        prefs.edit().putString(KEY_ACTIVE_PROFILE, id).apply()
    }

    fun loadToken(profileId: String): String? = prefs.getString("$KEY_TOKEN_PREFIX$profileId", null)

    fun saveToken(profileId: String, token: String) {
        prefs.edit().putString("$KEY_TOKEN_PREFIX$profileId", token).apply()
    }

    fun deleteToken(profileId: String) {
        prefs.edit().remove("$KEY_TOKEN_PREFIX$profileId").apply()
    }

    fun loadAppearance(): String = prefs.getString(KEY_APPEARANCE, "system") ?: "system"

    fun saveAppearance(raw: String) {
        prefs.edit().putString(KEY_APPEARANCE, raw).apply()
    }

    fun loadHeroBotId(): String? = prefs.getString(KEY_HERO_BOT, null)

    fun saveHeroBotId(botId: String?) {
        prefs.edit().putString(KEY_HERO_BOT, botId).apply()
    }

    fun loadLocalShapes(): Map<String, String> {
        val raw = prefs.getString(KEY_LOCAL_SHAPES, null) ?: return emptyMap()
        return runCatching { WireJson.decodeFromString<Map<String, String>>(raw) }.getOrDefault(emptyMap())
    }

    fun saveLocalShapes(shapes: Map<String, String>) {
        prefs.edit().putString(KEY_LOCAL_SHAPES, WireJson.encodeToString(shapes)).apply()
    }

    fun loadHostScreenUrl(): String = prefs.getString(KEY_HOST_SCREEN_URL, "") ?: ""

    fun saveHostScreenUrl(url: String) {
        prefs.edit().putString(KEY_HOST_SCREEN_URL, url.trim()).apply()
    }

    fun loadHostScreenToken(): String = prefs.getString(KEY_HOST_SCREEN_TOKEN, "") ?: ""

    fun saveHostScreenToken(token: String) {
        prefs.edit().putString(KEY_HOST_SCREEN_TOKEN, token.trim()).apply()
    }

    companion object {
        private const val KEY_PROFILES = "profiles_v1"
        private const val KEY_ACTIVE_PROFILE = "active_profile_v1"
        private const val KEY_TOKEN_PREFIX = "token_v1_"
        private const val KEY_APPEARANCE = "appearance_v1"
        private const val KEY_HERO_BOT = "hero_bot_v1"
        private const val KEY_LOCAL_SHAPES = "local_shapes_v1"
        private const val KEY_HOST_SCREEN_URL = "host_screen_url_v1"
        private const val KEY_HOST_SCREEN_TOKEN = "host_screen_token_v1"
    }
}
