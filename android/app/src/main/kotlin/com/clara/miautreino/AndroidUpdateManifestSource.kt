package com.clara.miautreino

import android.content.SharedPreferences
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

internal class UpdateManifestException(val code: String) : Exception(code)

internal data class AndroidUpdateManifest(val tag: String, val apkUrl: String, val notes: String)

internal fun parseAndroidUpdateManifest(payload: String): AndroidUpdateManifest {
    val value = JSONObject(payload)
    require(value.optInt("schema") == 1 && value.optString("app") == "miau-treino")
    val tag = value.optString("tag")
    require(tag.matches(Regex("v[0-9]+[.][0-9]+[.][0-9]+")))
    val apk = "https://github.com/claralimasilva/miau-treino/releases/download/$tag/miau-treino.apk"
    require(value.optString("apkUrl") == apk && value.optString("checksumUrl") == "$apk.sha256")
    return AndroidUpdateManifest(tag, apk, value.optString("notes").take(16000))
}

internal fun updateRetryAt(now: Long, retryAfter: String?, reset: String?): Long {
    val delay = retryAfter?.toLongOrNull()?.coerceIn(0L, 86400L)?.times(1000L) ?: 0L
    val limit = reset?.toLongOrNull()?.coerceIn(0L, Long.MAX_VALUE / 1000)?.times(1000L) ?: 0L
    return maxOf(now + 60000L, now + delay, limit).coerceAtMost(now + 86400000L)
}

// Static HTTPS endpoints only. No unauthenticated GitHub REST API requests.
internal class AndroidUpdateManifestSource(private val prefs: SharedPreferences) {
    private val sources = listOf(
        "https://claralimasilva.github.io/miau-treino/version.json",
        "https://github.com/claralimasilva/miau-treino/releases/latest/download/version.json"
    )

    fun latest(): AndroidUpdateManifest {
        val now = System.currentTimeMillis()
        val cachedAt = prefs.getLong("manifest_checked_at", 0L)
        if (now >= cachedAt && now - cachedAt < 300000L) {
            try {
                return parseAndroidUpdateManifest(prefs.getString("manifest_json", "") ?: "")
            } catch (_: Exception) { /* fetch a valid manifest instead */ }
        }
        var best: AndroidUpdateManifest? = null
        var bestPayload: String? = null
        var limited = false
        for ((index, source) in sources.withIndex()) {
            val key = "manifest_retry_$index"
            if (prefs.getLong(key, 0L) > now) {
                limited = true
                continue
            }
            var conn: HttpURLConnection? = null
            try {
                conn = URL(source).openConnection() as HttpURLConnection
                conn.connectTimeout = 10000
                conn.readTimeout = 10000
                conn.useCaches = false
                conn.setRequestProperty("Cache-Control", "no-cache")
                conn.setRequestProperty("User-Agent", "Miau-Treino-Android")
                val status = conn.responseCode
                if (status == 403 || status == 429) {
                    limited = true
                    prefs.edit().putLong(key, updateRetryAt(now, conn.getHeaderField("Retry-After"), conn.getHeaderField("X-RateLimit-Reset"))).apply()
                    continue
                }
                if (status != 200) continue
                val payload = conn.inputStream.bufferedReader(Charsets.UTF_8).use { reader ->
                    val buffer = CharArray(4096)
                    val out = StringBuilder()
                    while (true) {
                        val count = reader.read(buffer)
                        if (count < 0) break
                        if (out.length + count > 200000) throw IllegalArgumentException("Manifest too large")
                        out.append(buffer, 0, count)
                    }
                    out.toString()
                }
                val manifest = parseAndroidUpdateManifest(payload)
                if (best == null || newerManifestTag(manifest.tag, best.tag)) {
                    best = manifest
                    bestPayload = payload
                }
                prefs.edit().remove(key).apply()
            } catch (_: Exception) {
                // A missing Pages manifest or temporary failure does not block the other endpoint.
            } finally {
                conn?.disconnect()
            }
        }
        val found = best ?: throw UpdateManifestException(if (limited) "rate_limited" else "network_error")
        prefs.edit().putLong("manifest_checked_at", now).putString("manifest_json", bestPayload).apply()
        return found
    }
}

internal fun newerManifestTag(left: String, right: String): Boolean {
    val a = left.removePrefix("v").split(".").map { it.toBigInteger() }
    val b = right.removePrefix("v").split(".").map { it.toBigInteger() }
    for (i in 0..2) {
        if (a[i] != b[i]) return a[i] > b[i]
    }
    return false
}
