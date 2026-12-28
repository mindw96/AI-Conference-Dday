package dev.mindw.dday.data

import dev.mindw.dday.model.CustomDeadline
import dev.mindw.dday.model.isWebLink
import org.json.JSONArray
import org.json.JSONObject

internal fun encodeCustomDeadlines(deadlines: List<CustomDeadline>): String {
    val array = JSONArray()
    for (deadline in deadlines) {
        array.put(
            JSONObject()
                .put("id", deadline.id)
                .put("name", deadline.name)
                .put("label", deadline.label)
                .put("date", deadline.date)
                .put("time", deadline.time)
                .put("timezone", deadline.timezone)
                .put("url", deadline.url)
                .put("note", deadline.note),
        )
    }
    return array.toString()
}

internal fun decodeCustomDeadlines(text: String?): List<CustomDeadline> {
    val json = text?.let { runCatching { JSONArray(it) }.getOrNull() } ?: return emptyList()
    return (0 until json.length()).mapNotNull { index ->
        val item = json.optJSONObject(index) ?: return@mapNotNull null
        fun field(key: String) = (item.opt(key) as? String)?.takeIf { it.isNotBlank() }
        CustomDeadline(
            id = field("id") ?: return@mapNotNull null,
            name = field("name") ?: return@mapNotNull null,
            label = field("label") ?: "Deadline",
            date = field("date") ?: return@mapNotNull null,
            time = field("time"),
            timezone = field("timezone") ?: return@mapNotNull null,
            url = field("url")?.takeIf(::isWebLink),
            note = field("note"),
        )
    }
}
