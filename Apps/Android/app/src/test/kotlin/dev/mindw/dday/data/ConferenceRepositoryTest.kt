package dev.mindw.dday.data

import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class ConferenceRepositoryTest {
    @get:Rule val temp = TemporaryFolder()

    private val cache get() = temp.root.resolve("conferences.json")
    private val bundle = catalog("bundle", "2026-01-01", "2026-06-12", "2026-02-01")

    @Test
    fun lastUpdateReflectsSavedCatalogIncludingOlderInstalls() = runBlocking {
        val repo = ConferenceRepository(cache) { bundle.byteInputStream() }
        repo.load()
        assertEquals(null, repo.lastUpdate())
        cache.writeText(bundle)
        val saved = cache.lastModified()
        repo.load()
        assertEquals(saved, repo.lastUpdate()?.toEpochMilli())
        cache.writeText("not JSON")
        repo.load()
        assertEquals(null, repo.lastUpdate())
    }

    @Test
    fun usesBundleWhenCacheIsAbsentOrOlder() {
        assertEquals("bundle", load())
        cache.writeText(catalog("cache", "2026-03-01", "2026-06-11", "2026-04-01"))
        assertEquals("bundle", load())
    }

    @Test
    fun prefersCacheOnTiesOrNewerDates() {
        for (date in listOf("2026-06-12", "2026-06-13")) {
            cache.writeText(catalog("cache", "2026-03-01", date, "2026-04-01"))
            assertEquals("cache", load())
        }
    }

    @Test
    fun deletesCorruptCacheAndUsesBundle() {
        for (invalid in listOf("not JSON", catalog("cache", "2026-02-30"))) {
            cache.writeText(invalid)
            assertEquals("bundle", load())
            assertFalse(cache.exists())
        }
    }

    @Test
    fun usesValidCacheEvenWhenBundleIsInvalid() {
        cache.writeText(catalog("cache", "2026-06-11"))
        assertEquals("cache", load("not JSON"))
    }

    private fun load(asset: String = bundle) = runBlocking {
        ConferenceRepository(cache) { asset.byteInputStream() }.load().first().name
    }

    private fun catalog(name: String, vararg dates: String) =
        dates.mapIndexed { index, date ->
            """{
              "id":"$name-$index", "name":"$name", "fullName":"Test Conference",
              "year":2026, "field":["testing"], "subcategory":"ml", "location":"Online",
              "websiteUrl":"https://example.org", "sourceUrl":"https://example.org",
              "sourceCheckedAt":"$date", "timezone":"AoE",
              "deadlines":[{"id":"paper","label":"Paper","date":"2026-07-01",
                "time":null,"timezone":"AoE","type":"submission","isPrimary":true}]
            }"""
        }.joinToString(prefix = "[", postfix = "]")
}
