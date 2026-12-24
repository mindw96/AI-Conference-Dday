package dev.mindw.dday.widget

import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.Instant
import java.time.ZonedDateTime

class WidgetMidnightTest {
    @Test
    fun midnightSchedulesTheFollowingLocalDate() {
        assertEquals(
            Instant.parse("2026-12-31T15:00:00Z"),
            nextWidgetMidnight(ZonedDateTime.parse("2026-12-31T00:00+09:00[Asia/Seoul]")),
        )
    }

    @Test
    fun daylightSavingChangesDoNotShiftMidnight() {
        assertEquals(
            Instant.parse("2026-03-09T07:00:00Z"),
            nextWidgetMidnight(ZonedDateTime.parse("2026-03-08T00:00-08:00[America/Los_Angeles]")),
        )
        assertEquals(
            Instant.parse("2026-11-02T08:00:00Z"),
            nextWidgetMidnight(ZonedDateTime.parse("2026-11-01T00:00-07:00[America/Los_Angeles]")),
        )
    }
}
