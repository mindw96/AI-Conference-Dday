package dev.mindw.dday.ui

import dev.mindw.dday.model.Conference
import dev.mindw.dday.model.ConferenceDeadline
import dev.mindw.dday.model.ConferenceSubcategory
import dev.mindw.dday.model.DeadlineKind
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ConferenceSearchTest {
    private val conference = Conference(
        "acl-2027", "ACL", "Association for Computational Linguistics", 2027,
        listOf("natural-language-processing"), ConferenceSubcategory.Nlp, "Kyoto, Japan",
        "", "", "2026-11-27", "AoE",
        listOf(
            "registration" to DeadlineKind.Abstract,
            "round-2-registration" to DeadlineKind.Abstract,
            "abstract" to DeadlineKind.Abstract,
            "full-paper" to DeadlineKind.Submission,
            "round-2-full-paper" to DeadlineKind.Submission,
            "arr-submission" to DeadlineKind.Submission,
            "commitment" to DeadlineKind.Submission,
            "second-round-commitment" to DeadlineKind.Submission,
            "author-response" to DeadlineKind.Submission,
            "author-reviewer-discussion-end" to DeadlineKind.Submission,
            "rebuttal" to DeadlineKind.Submission,
            "supplementary" to DeadlineKind.Supplementary,
            "meta-reviews-released" to DeadlineKind.Notification,
            "notification" to DeadlineKind.Notification,
            "camera-ready" to DeadlineKind.CameraReady,
            "conference-start" to DeadlineKind.ConferenceStart,
            "main-conference-end" to DeadlineKind.ConferenceEnd,
        ).map { (id, type) -> ConferenceDeadline(id, id, "2027-01-04", null, "AoE", type, false) },
    )

    @Test
    fun paperFilterSeparatesResponsesCommitmentsAndDecisions() {
        val expected = listOf(
            "registration", "round-2-registration", "abstract", "full-paper", "round-2-full-paper", "arr-submission",
        )
        assertEquals(expected, conference.matching("", DeadlineFilter.Papers)?.deadlines?.map { it.id })
        val counts = DeadlineFilter.entries.map { conference.matching("", it)?.deadlines?.size }
        assertEquals(listOf(17, 6, 3, 3, 1, 1, 3, 2, 1, 1, 2), counts)
    }

    @Test
    fun searchUsesAllFieldsAndSpecificPhaseWithoutChangingCategoryPreferences() {
        val state = DdayUiState(conferences = listOf(conference))
        assertEquals(emptyList<Conference>(), state.filteredConferences())
        for (query in listOf("AcL2027", "acl 2027년", "Association for Computational", "KYOTO", "Japan", "NLP", "자연어 처리", "language processing")) {
            assertEquals(listOf(conference), state.copy(search = query).filteredConferences())
        }
        val match = state.copy(search = "acl ARR", filter = DeadlineFilter.Papers).filteredConferences().single()
        assertEquals(listOf("arr-submission"), match.deadlines.map { it.id })
        assertEquals(3, conference.matching("Kyoto 저자 답변", DeadlineFilter.All)?.deadlines?.size)
        assertNull(conference.matching("rebuttal", DeadlineFilter.Papers))
        assertNull(conference.matching("ICML", DeadlineFilter.All))
    }
}
