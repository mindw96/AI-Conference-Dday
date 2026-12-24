package dev.mindw.dday.ui

import dev.mindw.dday.model.AppLanguage
import dev.mindw.dday.model.Conference
import dev.mindw.dday.model.ConferenceDeadline
import dev.mindw.dday.model.ConferenceSubcategory
import dev.mindw.dday.model.DeadlineKind
import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.LocalDate
import java.time.ZoneOffset

class ConferencePeriodTest {
    private val strings = AppStrings(AppLanguage.English)
    private fun midnight(date: String) = LocalDate.parse(date).atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli()

    private fun conference(vararg dates: Triple<String, String, String>) = Conference(
        "sample", "Sample", "Sample Conference", 2027, emptyList(), ConferenceSubcategory.MachineLearning,
        "", "https://example.org", "https://example.org", "2026-12-20", "AoE",
        dates.map { (id, date, label) ->
            val kind = if (id.endsWith("-start")) DeadlineKind.ConferenceStart else DeadlineKind.ConferenceEnd
            ConferenceDeadline(id, label, date, null, "AoE", kind, false)
        },
    )

    @Test
    fun exportEntireConferenceWhenMainSessionsEndEarlier() {
        val sample = conference(
            Triple("conference-start", "2027-07-31", "Conference Start (All Events)"),
            Triple("main-conference-start", "2027-08-02", "Main Conference Start"),
            Triple("main-conference-end", "2027-08-04", "Main Conference End"),
            Triple("conference-end", "2027-08-06", "Conference End (All Events)"),
        )
        val draft = conferencePeriodDrafts(sample, strings).single()
        assertEquals(true, draft.allDay)
        assertEquals(midnight("2027-07-31"), draft.startMillis)
        assertEquals(midnight("2027-08-07"), draft.endMillis)
    }

    @Test
    fun pairsVenuesByIdAndPrioritizesUnprefixedPair() {
        val sample = conference(
            Triple("atlanta-conference-start", "2026-12-09", "Atlanta Main Conference Start"),
            Triple("conference-start", "2026-12-08", "Sydney Main Conference Start"),
            Triple("paris-conference-start", "2026-12-09", "Paris Main Conference Start"),
            Triple("paris-conference-end", "2026-12-11", "Paris Main Conference End"),
            Triple("conference-end", "2026-12-10", "Sydney Main Conference End"),
            Triple("atlanta-conference-end", "2026-12-11", "Atlanta Main Conference End"),
        )
        val drafts = conferencePeriodDrafts(sample, strings)
        assertEquals(listOf("Sydney", "Atlanta", "Paris"), drafts.map { it.title.substringAfter('(').removeSuffix(")") })
        assertEquals(listOf("2026-12-08", "2026-12-09", "2026-12-09").map(::midnight), drafts.map { it.startMillis })
        assertEquals(listOf("2026-12-11", "2026-12-12", "2026-12-12").map(::midnight), drafts.map { it.endMillis })
    }

    @Test
    fun venueNamesComeFromLabels() {
        val sample = conference(
            Triple("conference-start", "2027-08-07", "Conference Start (Kyoto)"),
            Triple("conference-end", "2027-08-13", "Conference End (Kyoto)"),
            Triple("remote-conference-start", "2027-08-15", "Hengqin Satellite Event Start"),
            Triple("remote-conference-end", "2027-08-17", "Hengqin Satellite Event End"),
        )
        val drafts = conferencePeriodDrafts(sample, AppStrings(AppLanguage.Korean))
        assertEquals(listOf("Sample - 학회 기간 (Kyoto)", "Sample - 학회 기간 (Hengqin)"), drafts.map { it.title })
        assertEquals(midnight("2027-08-14"), drafts.first().endMillis)
        assertEquals(midnight("2027-08-15"), drafts.last().startMillis)
        assertEquals(midnight("2027-08-18"), drafts.last().endMillis)
    }

    @Test
    fun fallsBackToACompletePairThenOneKnownDay() {
        val start = Triple("conference-start", "2027-06-21", "Conference Start")
        val mainStart = Triple("main-conference-start", "2027-06-22", "Main Conference Start")
        val mainEnd = Triple("main-conference-end", "2027-06-24", "Main Conference End")
        fun draft(vararg dates: Triple<String, String, String>) =
            conferencePeriodDrafts(conference(*dates), strings).single()
        assertEquals(midnight("2027-06-22"), draft(start, mainStart, mainEnd).startMillis)
        assertEquals(midnight("2027-06-25"), draft(start, mainStart, mainEnd).endMillis)
        assertEquals(midnight("2027-06-22"), draft(start, mainEnd).endMillis)
        assertEquals(midnight("2027-06-24"), draft(mainEnd).startMillis)
        assertEquals(midnight("2027-06-25"), draft(mainEnd).endMillis)
    }
}
