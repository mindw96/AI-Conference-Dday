package dev.mindw.dday.data

import android.content.Context
import androidx.core.util.AtomicFile
import dev.mindw.dday.model.Conference
import dev.mindw.dday.model.ConferenceDeadline
import dev.mindw.dday.model.ConferenceSubcategory
import dev.mindw.dday.model.DeadlineKind
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URI
import java.net.URL
import java.time.Instant
import java.time.LocalDate

class ConferenceRepository internal constructor(
    private val cacheFile: File,
    private val openAsset: (String) -> InputStream,
) {
    constructor(context: Context) : this(
        File(context.applicationContext.filesDir, CACHE_FILENAME),
        context.applicationContext.assets::open,
    )

    private val atomicCacheFile = AtomicFile(cacheFile)

    suspend fun load(): List<Conference> = withContext(Dispatchers.IO) {
        val cache = loadCached() ?: return@withContext loadBundled()
        val bundle = try {
            loadBundled()
        } catch (_: Exception) {
            return@withContext cache
        }
        if (bundle.latestSourceCheck() > cache.latestSourceCheck()) bundle else cache
    }

    suspend fun lastUpdate(): Instant? = withContext(Dispatchers.IO) {
        cacheFile.lastModified().takeIf { it > 0 }?.let(Instant::ofEpochMilli)
    }

    suspend fun refresh(): List<Conference> = withContext(Dispatchers.IO) {
        val url = URL(DATA_URL)
        require(url.protocol == "https") { "Conference data must use HTTPS." }

        val connection = (url.openConnection() as HttpURLConnection).apply {
            connectTimeout = 15_000
            readTimeout = 30_000
            instanceFollowRedirects = true
            useCaches = false
            setRequestProperty("Accept", "application/json")
        }

        try {
            connection.connect()
            require(connection.responseCode in 200..299) {
                "Server returned HTTP ${connection.responseCode}."
            }

            val declaredLength = connection.contentLengthLong
            require(declaredLength <= MAX_DOWNLOAD_BYTES || declaredLength < 0) {
                "Conference data is larger than 5 MB."
            }

            val bytes = connection.inputStream.use(::readLimited)
            val text = bytes.toString(Charsets.UTF_8)
            val parsed = parse(text)
            writeCache(bytes)
            parsed
        } finally {
            connection.disconnect()
        }
    }

    // ISO dates sort chronologically. An empty catalog has no check date.
    private fun List<Conference>.latestSourceCheck(): String = maxOfOrNull { it.sourceCheckedAt }.orEmpty()

    private fun loadCached(): List<Conference>? {
        if (!cacheFile.isFile) {
            return null
        }

        return try {
            atomicCacheFile.openRead()
                .bufferedReader()
                .use { parse(it.readText()) }
        } catch (_: Exception) {
            atomicCacheFile.delete()
            null
        }
    }

    private fun loadBundled(): List<Conference> =
        openAsset(ASSET_FILENAME)
            .bufferedReader()
            .use { parse(it.readText()) }

    private fun writeCache(bytes: ByteArray) {
        val output = atomicCacheFile.startWrite()
        try {
            output.write(bytes)
            atomicCacheFile.finishWrite(output)
        } catch (error: Exception) {
            atomicCacheFile.failWrite(output)
            throw error
        }
    }

    private fun parse(text: String): List<Conference> {
        val array = JSONArray(text)
        return buildList(array.length()) {
            for (index in 0 until array.length()) {
                add(parseConference(array.getJSONObject(index)))
            }
        }
    }

    private fun parseConference(json: JSONObject): Conference {
        val deadlines = json.getJSONArray("deadlines")
        return Conference(
            id = json.getString("id"),
            name = json.getString("name"),
            fullName = json.getString("fullName"),
            year = json.getInt("year"),
            fields = json.getJSONArray("field").toStringList(),
            subcategory = ConferenceSubcategory.fromRawValue(json.getString("subcategory")),
            location = json.getString("location"),
            websiteUrl = json.getString("websiteUrl").validatedWebUrl(),
            sourceUrl = json.getString("sourceUrl").validatedWebUrl(),
            sourceCheckedAt = json.getString("sourceCheckedAt").also {
                require(it.length == 10 && LocalDate.parse(it).year > 0)
            },
            timezone = json.getString("timezone"),
            deadlines = buildList(deadlines.length()) {
                for (index in 0 until deadlines.length()) {
                    add(parseDeadline(deadlines.getJSONObject(index)))
                }
            },
        )
    }

    private fun parseDeadline(json: JSONObject): ConferenceDeadline =
        ConferenceDeadline(
            id = json.getString("id"),
            label = json.getString("label"),
            date = json.getString("date"),
            time = json.optString("time").takeIf { it.isNotBlank() && it != "null" },
            timezone = json.getString("timezone"),
            type = DeadlineKind.fromRawValue(json.getString("type")),
            isPrimary = json.optBoolean("isPrimary", false),
        )

    private fun readLimited(input: InputStream): ByteArray {
        val output = ByteArrayOutputStream()
        val buffer = ByteArray(DEFAULT_BUFFER_SIZE)
        var total = 0

        while (true) {
            val count = input.read(buffer)
            if (count < 0) {
                break
            }
            total += count
            require(total <= MAX_DOWNLOAD_BYTES) {
                "Conference data is larger than 5 MB."
            }
            output.write(buffer, 0, count)
        }

        return output.toByteArray()
    }

    private fun JSONArray.toStringList(): List<String> =
        buildList(length()) {
            for (index in 0 until length()) {
                add(getString(index))
            }
        }

    private fun String.validatedWebUrl(): String {
        val uri = URI(this)
        require(uri.scheme == "https" || uri.scheme == "http") {
            "Unsupported URL scheme."
        }
        return this
    }

    private companion object {
        const val ASSET_FILENAME = "conferences.json"
        const val CACHE_FILENAME = "conferences.json"
        const val MAX_DOWNLOAD_BYTES = 5 * 1024 * 1024
        const val DATA_URL =
            "https://raw.githubusercontent.com/mindw96/AI-Conference-Dday/main/data/conferences.json"
    }
}
