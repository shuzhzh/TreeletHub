package com.treelet.treelethub.hub

import android.content.Context
import android.content.SharedPreferences
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKeys
import kotlinx.serialization.Serializable
import kotlinx.serialization.decodeFromString
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json

@Serializable
data class HubPairingCache(
    val pin: String,
    val bonjourServiceName: String? = null,
)

object HubPairingStore {
    private const val LEGACY_PREFS = "treelethub.prefs"
    private const val SECURE_PREFS = "treelethub.secure"
    private const val KEY_PAIRING = "treelethub.pairing.cache.v1"

    private val json = Json { ignoreUnknownKeys = true }

    fun load(context: Context): HubPairingCache? {
        migrateIfNeeded(context)
        val raw = securePrefs(context).getString(KEY_PAIRING, null) ?: return null
        return try {
            json.decodeFromString(HubPairingCache.serializer(), raw)
        } catch (_: Exception) {
            null
        }
    }

    fun save(context: Context, cache: HubPairingCache) {
        migrateIfNeeded(context)
        val s = json.encodeToString(HubPairingCache.serializer(), cache)
        securePrefs(context).edit().putString(KEY_PAIRING, s).apply()
    }

    fun clear(context: Context) {
        securePrefs(context).edit().remove(KEY_PAIRING).apply()
        context.getSharedPreferences(LEGACY_PREFS, Context.MODE_PRIVATE)
            .edit()
            .remove(KEY_PAIRING)
            .apply()
    }

    private fun migrateIfNeeded(context: Context) {
        val legacy = context.getSharedPreferences(LEGACY_PREFS, Context.MODE_PRIVATE)
        val raw = legacy.getString(KEY_PAIRING, null) ?: return
        val dest = securePrefs(context)
        if (dest.getString(KEY_PAIRING, null).isNullOrEmpty()) {
            dest.edit().putString(KEY_PAIRING, raw).apply()
        }
        legacy.edit().remove(KEY_PAIRING).apply()
    }

    private fun securePrefs(context: Context): SharedPreferences {
        val masterKeyAlias = MasterKeys.getOrCreate(MasterKeys.AES256_GCM_SPEC)
        return EncryptedSharedPreferences.create(
            SECURE_PREFS,
            masterKeyAlias,
            context,
            EncryptedSharedPreferences.PrefKeyEncryptionScheme.AES256_SIV,
            EncryptedSharedPreferences.PrefValueEncryptionScheme.AES256_GCM,
        )
    }
}
