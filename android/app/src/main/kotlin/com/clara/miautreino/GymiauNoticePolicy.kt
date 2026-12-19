package com.clara.miautreino

internal object GymiauNoticePolicy {
    const val MAX_ITEMS = 20
    const val MAX_SEEN = 160
    const val PUBLIC_TITLE = "GymCats"
    const val PUBLIC_TEXT = "Você tem uma novidade no GymCats."
    private val idPattern = Regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$")
    private val controls = Regex("[\\p{Cc}\\u202a-\\u202e\\u2066-\\u2069]")
    private val spaces = Regex("\\s+")

    data class Notice(val id: String, val title: String, val text: String)

    fun parse(raw: Map<*, *>): Notice? {
        val id = raw["id"] as? String ?: return null
        if (!idPattern.matches(id)) return null
        val name = cleaned(raw["actorName"] as? String, 64).ifEmpty { "Alguém" }
        val (title, text) = when (raw["kind"]) {
            "comment" -> "Novo comentário" to "$name comentou na sua publicação."
            "reaction" -> "Nova reação" to "$name reagiu à sua publicação."
            "post" -> {
                val caption = cleaned(raw["caption"] as? String, 160)
                "Nova publicação no GymCats" to if (caption.isEmpty()) {
                    "$name publicou no grupo."
                } else {
                    "$name: $caption"
                }
            }
            else -> return null
        }
        return Notice(id.lowercase(java.util.Locale.ROOT), title, text)
    }

    fun remember(previous: List<String>, delivered: List<String>): List<String> =
        (previous + delivered).distinct().takeLast(MAX_SEEN)

    private fun cleaned(input: String?, length: Int): String {
        val value = input.orEmpty().take(2048).replace(controls, " ")
            .replace(spaces, " ").trim()
        if (value.codePointCount(0, value.length) <= length) return value
        return value.substring(0, value.offsetByCodePoints(0, length - 1)).trimEnd() + "…"
    }
}
