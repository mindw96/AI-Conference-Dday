package dev.mindw.dday.ui

import dev.mindw.dday.model.Conference
import dev.mindw.dday.model.ConferenceDeadline
import dev.mindw.dday.model.ConferenceSubcategory
import dev.mindw.dday.model.DeadlineKind

enum class DeadlineFilter(val ko: String, val en: String) {
    All("전체 일정", "All events"),
    Papers("논문 제출만", "Paper submissions only"),
    Abstract("초록·등록", "Abstract / Registration"),
    FullPaper("본문 제출", "Full paper"),
    Supplementary("추가 자료", "Supplementary"),
    Reviews("리뷰 공개", "Reviews released"),
    Response("저자 답변·토론", "Author response & discussion"),
    Commitment("커밋먼트", "Commitment"),
    Notification("결과 발표", "Decisions"),
    CameraReady("최종 원고", "Camera-ready"),
    ConferencePeriod("학회 개최", "Conference dates");

    fun accepts(phase: DeadlineFilter): Boolean =
        this == All || this == phase || (this == Papers && (phase == Abstract || phase == FullPaper))
}

// The public catalog groups author responses and commitments under submission.
internal val ConferenceDeadline.phase: DeadlineFilter
    get() = when (type) {
        DeadlineKind.Abstract -> DeadlineFilter.Abstract
        DeadlineKind.Submission -> when {
            id.endsWith("commitment") -> DeadlineFilter.Commitment
            id == "author-response" || id == "author-reviewer-discussion-end" || id == "rebuttal" -> DeadlineFilter.Response
            else -> DeadlineFilter.FullPaper
        }
        DeadlineKind.Notification ->
            if (id.endsWith("reviews-released")) DeadlineFilter.Reviews else DeadlineFilter.Notification
        DeadlineKind.Supplementary -> DeadlineFilter.Supplementary
        DeadlineKind.CameraReady -> DeadlineFilter.CameraReady
        DeadlineKind.ConferenceStart, DeadlineKind.ConferenceEnd -> DeadlineFilter.ConferencePeriod
    }

private val searchSeparator = Regex("[\\s-]+")

internal fun Conference.matching(query: String, filter: DeadlineFilter): Conference? {
    if (query.isBlank() && filter == DeadlineFilter.All) return this
    val terms = query.replace("년", " ").trim().split(searchSeparator)
    val category = when (subcategory) {
        ConferenceSubcategory.MachineLearning -> "ML Machine Learning 머신러닝 기계학습"
        ConferenceSubcategory.ComputerVision -> "CV Computer Vision 컴퓨터 비전"
        ConferenceSubcategory.Nlp -> "NLP Natural Language Processing 자연어 처리 자연어처리"
        ConferenceSubcategory.GeneralAi -> "AI General AI 일반 인공지능"
    }
    val metadata = "$name $name$year $fullName $location $category ${fields.joinToString(" ")}"
    val unmatched = terms.filterNot { metadata.contains(it, ignoreCase = true) }
    val matches = deadlines.filter { deadline ->
        val phase = deadline.phase
        filter.accepts(phase) && unmatched.all { term ->
            val alias = if (phase == DeadlineFilter.Response) "rebuttal" else ""
            "${deadline.label} ${deadline.id} ${phase.en} ${phase.ko} $alias".contains(term, ignoreCase = true)
        }
    }
    return if (matches.isEmpty()) null else copy(deadlines = matches)
}

internal fun DdayUiState.filteredConferences(): List<Conference> = conferences
    .filter { search.isNotBlank() || it.subcategory in selectedCategories }
    .mapNotNull { it.matching(search, filter) }
