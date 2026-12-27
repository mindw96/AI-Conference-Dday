package dev.mindw.dday.ui

import dev.mindw.dday.data.decodeCustomDeadlines
import dev.mindw.dday.data.encodeCustomDeadlines
import dev.mindw.dday.model.CustomDeadline
import dev.mindw.dday.model.DeadlineSource
import dev.mindw.dday.model.isWebLink
import dev.mindw.dday.model.toSummary
import dev.mindw.dday.model.validDateAndTime
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

class CustomDeadlineTest {
    private val paper = CustomDeadline("local", "Paper", "Draft", "2027-01-10", "23:59", "AoE")

    @Test
    fun oldAndNewRecordsShareTheWidgetDecoder() {
        val old = """[{"id":"local","name":"Paper","label":"Draft","date":"2027-01-10","time":"23:59","timezone":"AoE"}]"""
        assertEquals(paper, decodeCustomDeadlines(old).single())
        val updated = paper.copy(time = null, url = "https://example.com/paper?x=1", note = "개정\nDraft")
        val restored = decodeCustomDeadlines(encodeCustomDeadlines(listOf(paper, updated.copy(id = "two"))))
        assertEquals(listOf(paper, updated.copy(id = "two")), restored)
        val dateOnly = requireNotNull(restored.last().toSummary(Instant.parse("2027-01-10T15:00:00Z")))
        assertEquals("2027-01-10 AoE", dateOnly.sourceDateText)
        assertEquals("2027-01-10", dateOnly.localDateText())
        assertEquals("D-Day", dateOnly.display.text)
    }

    @Test
    fun editingKeepsTheMainSelectionAndOrder() {
        val first = DdayUiState().savingCustomDeadline(paper)
        val second = paper.copy(id = "second")
        val state = first.savingCustomDeadline(second)
        assertEquals(DeadlineSource.CustomSource("second"), state.selectedSource)
        val draft = paper.copy(time = null, name = "New")
        for (source in listOf(first.selectedSource, state.selectedSource, DeadlineSource.ConferenceSource("a", "b"), null)) {
            val edited = state.copy(selectedSource = source).savingCustomDeadline(draft)
            assertEquals(source, edited.selectedSource)
            assertEquals(listOf(draft, second), edited.customDeadlines)
        }
    }

    @Test
    fun dateEditsRespectSourceZoneAndRejectDstGaps() {
        assertEquals(Instant.parse("2027-01-11T11:59:00Z"), paper.toSummary()?.display?.deadlineInstant)
        assertEquals(Instant.parse("2027-01-10T23:59:00Z"), paper.copy(timezone = "UTC").toSummary()?.display?.deadlineInstant)
        assertEquals(Instant.parse("2027-01-10T14:59:00Z"), paper.copy(timezone = "Asia/Seoul").toSummary()?.display?.deadlineInstant)
        val gap = paper.copy(date = "2027-03-14", time = "02:30", timezone = "America/Los_Angeles")
        assertFalse(gap.validDateAndTime())
        assertTrue(gap.copy(time = null).validDateAndTime())
        assertTrue(gap.copy(time = "03:00").validDateAndTime())
        assertFalse(paper.copy(timezone = "Unknown/Zone").validDateAndTime())
    }

    @Test
    fun onlyHttpAndHttpsLinksWithAHostCanOpen() {
        assertTrue(isWebLink("https://example.org/view?id=a#details"))
        assertTrue(isWebLink("http://example.org"))
        for (value in listOf("ftp://example.com", "file:///test", "javascript:alert(1)", "https:", "https:///page", "https://a:b@example.org", "http://bad host", "http://example.org:99999")) {
            assertFalse(value, isWebLink(value))
            val text = encodeCustomDeadlines(listOf(paper.copy(url = value)))
            assertNull(decodeCustomDeadlines(text).single().url)
        }
    }
}
