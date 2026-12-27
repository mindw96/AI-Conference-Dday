import Foundation

/// Keep the public catalog's seven wire types compatible with older app versions.
public enum DeadlineFilter: String, CaseIterable, Sendable {
    case all, papers, abstract, fullPaper, supplementary, reviews, response, commitment, decision, cameraReady, conference

    public func title(korean: Bool) -> String {
        switch self {
        case .all: korean ? "전체 일정" : "All events"
        case .papers: korean ? "논문 제출만" : "Paper submissions only"
        case .abstract: korean ? "초록·등록" : "Abstracts & registration"
        case .fullPaper: korean ? "본문·ARR 제출" : "Full papers & ARR"
        case .supplementary: korean ? "추가 자료" : "Supplementary material"
        case .reviews: korean ? "리뷰 공개" : "Reviews released"
        case .response: korean ? "저자 답변·토론" : "Author response & discussion"
        case .commitment: korean ? "커밋먼트" : "Commitment"
        case .decision: korean ? "결과 발표" : "Decisions"
        case .cameraReady: korean ? "최종 원고" : "Camera-ready"
        case .conference: korean ? "학회 개최" : "Conference dates"
        }
    }

    public func includes(_ deadline: ConferenceDeadline) -> Bool {
        if self == .all { return true }
        let phase = deadline.phaseFilter
        return self == .papers ? phase == .abstract || phase == .fullPaper : self == phase
    }
}

private extension ConferenceDeadline {
    var phaseFilter: DeadlineFilter {
        switch type {
        case .abstract: return .abstract
        case .submission:
            switch id {
            case "author-response", "rebuttal", "author-reviewer-discussion-end": return .response
            case "commitment", "second-round-commitment": return .commitment
            default: return .fullPaper
            }
        case .notification: return id.hasSuffix("reviews-released") ? .reviews : .decision
        case .supplementary: return .supplementary
        case .cameraReady: return .cameraReady
        case .conferenceStart, .conferenceEnd: return .conference
        }
    }
}

public struct ConferenceQuery: Sendable {
    private let terms: [String]
    public let filter: DeadlineFilter
    public var hasText: Bool { !terms.isEmpty }

    public init(_ text: String = "", filter: DeadlineFilter = .all) {
        self.filter = filter
        terms = text.replacingOccurrences(of: "년", with: " ").split(whereSeparator: \.isWhitespace).map(String.init)
    }

    public func deadlines(in conference: Conference) -> [ConferenceDeadline] {
        let matches = filter == .all ? conference.deadlines : conference.deadlines.filter(filter.includes)
        guard hasText, !matches.isEmpty else { return matches }
        let category: String = switch conference.subcategory {
        case .ml: "ML Machine Learning 머신러닝 기계학습"
        case .cv: "CV Computer Vision 컴퓨터 비전"
        case .nlp: "NLP Natural Language Processing 자연어 처리 자연어처리"
        case .generalAI: "AI General AI 일반 인공지능"
        }
        let overview = [conference.name, conference.fullName, conference.name + String(conference.year),
                        category, conference.location, conference.field.joined(separator: " ")]
            .joined(separator: " ")
        let remaining = terms.filter { !overview.localizedStandardContains($0) }
        guard !remaining.isEmpty else { return matches }
        return matches.filter { deadline in
            let phase = deadline.phaseFilter
            let text = [deadline.id, deadline.label, phase.title(korean: true), phase.title(korean: false),
                        phase == .response ? "rebuttal" : ""].joined(separator: " ")
            return remaining.allSatisfy { text.localizedStandardContains($0) }
        }
    }
}
