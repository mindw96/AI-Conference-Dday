package dev.mindw.dday.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.time.Instant
import java.time.ZoneId

class DeadlineCalculatorTest {
    @Test
    fun aoeDeadlineConvertsToKoreanLocalTime() {
        val deadline = fixtureDeadline(
            date = "2026-07-28",
            time = "23:59",
            timezone = "AoE",
        )

        val instant = DeadlineCalculator.instant(deadline)

        assertEquals(Instant.parse("2026-07-29T11:59:00Z"), instant)
        assertEquals(
            20,
            instant?.atZone(ZoneId.of("Asia/Seoul"))?.hour,
        )
    }

    @Test
    fun sameDayDeadlineUsesHourCountdown() {
        val deadline = fixtureDeadline(
            date = "2026-07-29",
            time = "23:59",
            timezone = "Asia/Seoul",
        )

        val display = DeadlineCalculator.display(
            deadline = deadline,
            now = Instant.parse("2026-07-29T01:00:00Z"),
            displayZone = ZoneId.of("Asia/Seoul"),
        )

        assertEquals("H-14", display?.text)
    }

    @Test
    fun invalidTimezoneIsRejected() {
        val deadline = fixtureDeadline(
            date = "2026-07-29",
            time = "23:59",
            timezone = "Not/A-Timezone",
        )

        assertNull(DeadlineCalculator.display(deadline))
    }

    @Test
    fun icmeUsesTheLaterMidnightWithoutPublishingATime() {
        val zone = ZoneId.of("Asia/Seoul")
        val end = Instant.parse("2026-12-31T12:00:00Z")
        val deadline = fixtureDeadline("2026-12-30", null, "AoE")
        for (kind in listOf(DeadlineKind.Abstract, DeadlineKind.Submission, DeadlineKind.Supplementary, DeadlineKind.CameraReady)) {
            for (instant in listOf("2026-12-30T03:00:00Z", "2026-12-31T00:00:00Z", "2026-12-31T11:59:00Z")) {
                val now = Instant.parse(instant)
                val display = requireNotNull(DeadlineCalculator.display(deadline.copy(type = kind), now, zone))
                assertEquals("D-Day", display.text)
                assertEquals(0L, display.days)
                assertEquals(end.epochSecond - now.epochSecond, display.remainingSeconds)
            }
            for (viewer in listOf(zone, ZoneId.of("UTC"), ZoneId.of("-12:00"), ZoneId.of("America/Los_Angeles"))) {
                val atEnd = requireNotNull(DeadlineCalculator.display(deadline.copy(type = kind), end, viewer))
                assertEquals("D+1", atEnd.text)
                assertEquals(-1L, atEnd.days)
                assertEquals(0L, atEnd.remainingSeconds)
            }
        }
        for (kind in listOf(DeadlineKind.Notification, DeadlineKind.ConferenceStart, DeadlineKind.ConferenceEnd)) {
            val midnight = Instant.parse("2026-12-30T15:00:00Z")
            val event = deadline.copy(type = kind)
            assertEquals("D-Day", DeadlineCalculator.display(event, midnight.minusSeconds(1), zone)?.text)
            assertEquals("D+1", DeadlineCalculator.display(event, midnight, zone)?.text)
            assertEquals(0L, DeadlineCalculator.display(event, midnight, zone)?.remainingSeconds)
        }
        assertEquals("M-1", DeadlineCalculator.display(deadline.copy(time = "23:59"), end.minusSeconds(120), zone)?.text)
    }

    @Test
    fun calendarMidnightsAcrossDst() {
        val west = ZoneId.of("America/Los_Angeles")
        val utc = ZoneId.of("UTC")
        for ((day, end) in listOf("2027-03-14" to "2027-03-15T07:00:00Z", "2027-11-07" to "2027-11-08T08:00:00Z")) {
            for ((source, viewer) in listOf(west to utc, utc to west)) {
                val event = fixtureDeadline(day, null, source.id)
                val last = DeadlineCalculator.display(event, Instant.parse(end).minusSeconds(1), viewer)
                assertEquals("D-Day", last?.text)
                assertEquals(1L, last?.remainingSeconds)
            }
        }
    }

    @Test
    fun publishedDatesStayUntimedInLabelsAndCalendar() {
        val paper = fixtureDeadline("2026-12-30", null, "AoE")
        val conference = Conference("icme-2027", "ICME", "ICME", 2027, emptyList(),
            ConferenceSubcategory.ComputerVision, "", "", "", "2026-12-01", "AoE", listOf(paper))
        for (kind in DeadlineKind.entries) {
            val summary = requireNotNull(conference.summaryFor(paper.copy(type = kind)))
            assertEquals("2026-12-30 AoE", summary.sourceDateText)
            assertEquals("2026-12-30", summary.localDateText())
            val draft = summary.calendarEventDraft("")
            assertEquals(true, draft.allDay)
            assertEquals(Instant.parse("2026-12-30T00:00:00Z").toEpochMilli(), draft.startMillis)
            assertEquals(Instant.parse("2026-12-31T00:00:00Z").toEpochMilli(), draft.endMillis)
        }
        val exact = requireNotNull(conference.summaryFor(paper.copy(time = "23:59"))).calendarEventDraft("")
        assertEquals(false, exact.allDay)
        assertEquals(Instant.parse("2026-12-31T11:59:00Z").toEpochMilli(), exact.startMillis)
        assertEquals(1_800_000L, exact.endMillis - exact.startMillis)
    }

    private fun fixtureDeadline(
        date: String,
        time: String?,
        timezone: String,
    ) = ConferenceDeadline(
        id = "fixture",
        label = "Deadline",
        date = date,
        time = time,
        timezone = timezone,
        type = DeadlineKind.Submission,
        isPrimary = true,
    )
}
