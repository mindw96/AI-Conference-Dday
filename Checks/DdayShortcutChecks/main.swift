import DdayCore
import Foundation

// Run with scripts/check_shortcuts.sh. These cases are independent of catalog refreshes.
let seoul = TimeZone(identifier: "Asia/Seoul")!
let dst = TimeZone(identifier: "America/Los_Angeles")!
let now = try Date("2027-01-21T15:00:00Z", strategy: .iso8601)
let link = URL(string: "https://example.org/call")!
let full = ConferenceDeadline(id: "full-paper", label: "Full Paper Submission Deadline",
                              date: "2027-01-22", time: "23:59", timezone: "AoE", type: .submission, isPrimary: true)
let abstract = ConferenceDeadline(id: "abstract", label: "Abstract Deadline",
                                  date: "2027-01-14", time: "23:59", timezone: "AoE", type: .abstract, isPrimary: false)
let decision = ConferenceDeadline(id: "notification", label: "Notification",
                                  date: "2027-01-22", time: nil, timezone: "AoE", type: .notification, isPrimary: false)
let start = ConferenceDeadline(id: "conference-start", label: "Conference Start",
                               date: "2027-01-22", time: nil, timezone: "Asia/Seoul", type: .conferenceStart, isPrimary: false)
func conference(_ name: String, _ year: Int, _ dates: [ConferenceDeadline], source: URL = link) -> Conference {
    Conference(id: "\(name)-\(year)", name: name,
               fullName: name == "ICML" ? "International Conference on Machine Learning" : name,
               year: year, field: [], subcategory: .ml, location: "", websiteUrl: link, sourceUrl: source,
               sourceCheckedAt: "2026-11-30", timezone: "AoE", deadlines: dates)
}
let catalog = ConferenceShortcutCatalog(store: ConferenceStore(conferences: [
    conference("ICML", 2027, [full, abstract, decision, start]),
    conference("ICML", 2026, [abstract]),
    conference("ACL", 2027, [abstract]),
    conference("NAACL", 2027, [abstract])
]))
let matches = catalog.matching("icml")
precondition(matches.count == 4 && Set(matches.map(\.id)).count == 4)
precondition(catalog.matching("ICML 2027").count == 3)
precondition(catalog.matching("2027년 ICML 초록").first?.deadline.id == "abstract")
precondition(catalog.matching("ICML2027 본문 마감").count == 1)
precondition(catalog.matching("International Conference on Machine Learning 2027").count == 3)
precondition(catalog.matching("ACL").count == 1)
precondition(catalog.matching("unknown").isEmpty)
precondition(!catalog.entries.contains(where: { $0.deadline.id == "conference-start" }))

let search = ConferenceShortcutCatalog(store: ConferenceStore(conferences: [
    conference("NeurIPS", 2026, [abstract, full]),
    conference("IJCAI-ECAI", 2026, [full]),
    conference("IJCAI", 2027, [abstract]),
    conference("NEUR", 2027, [full])
]))
precondition(search.matching("neur").map { $0.conference.name } == ["NEUR", "NeurIPS", "NeurIPS"])
precondition(search.matching("nEuR 2026년 초").map { $0.deadline.id } == ["abstract"])
precondition(search.matching("IJCAI").map { $0.conference.name } == ["IJCAI", "IJCAI-ECAI"])
precondition(search.matching("eurips").isEmpty)
precondition(catalog.matching("mach lea 2027").count == 3)

let icme = ConferenceDeadline(id: "full-paper", label: "Full Paper", date: "2026-12-30", time: nil,
                              timezone: "AoE", type: .submission, isPrimary: true)
let latePaper = ConferenceShortcutCatalog(store: ConferenceStore(conferences: [conference("ICME", 2027, [icme])]))
let morning = try Date("2026-12-31T00:00:00Z", strategy: .iso8601)
let icmeCutoff = try Date("2026-12-31T12:00:00Z", strategy: .iso8601)
for instant in [morning, icmeCutoff.addingTimeInterval(-1)] {
    let due = latePaper.upcoming(days: 1, now: instant, timeZone: seoul)
    precondition(due.count == 1)
    let text = due[0].text(now: instant, timeZone: seoul, korean: false)
    precondition(text.contains("D-Day") && text.contains("2026-12-30 AoE") && !text.contains("23:59"))
}
precondition(latePaper.upcoming(days: 1, now: icmeCutoff, timeZone: seoul).isEmpty)

let selected = catalog.matching("ICML 2027 Full paper")[0]
let english = selected.text(now: now, timeZone: seoul, korean: false)
let korean = selected.text(now: now, timeZone: seoul, korean: true)
precondition(english.contains("Jan 23, 2027") && english.contains("8:59") && english.contains("D-1"))
precondition(english.contains("2027-01-22 23:59 AoE") && english.contains(link.absoluteString))
precondition(korean.contains("본문 마감") && korean.contains("원문") && korean.contains("D-1"))
precondition(!selected.text(now: now, timeZone: seoul, includeDayCount: false, korean: true).contains("D-1"))

let dayOnly = catalog.matching("ICML 2027 Notification")[0].text(now: now, timeZone: seoul, korean: true)
precondition(dayOnly.contains("2027-01-22 AoE") && dayOnly.contains("시각 미공개") && !dayOnly.contains("23:59"))
precondition(dayOnly.contains("D-Day"))
precondition(catalog.upcoming(days: 1, now: now, timeZone: seoul).map(\.deadline.id) == ["notification"])
precondition(catalog.upcoming(days: 2, now: now, timeZone: seoul).map(\.deadline.id) == ["notification", "full-paper"])
let nextDay = try Date("2027-01-22T15:00:00Z", strategy: .iso8601)
precondition(catalog.upcoming(days: 1, now: nextDay, timeZone: seoul).map(\.deadline.id) == ["full-paper"])
let cutoff = try Date("2027-01-23T11:59:00Z", strategy: .iso8601)
precondition(catalog.upcoming(days: 1, now: cutoff, timeZone: seoul).isEmpty)
precondition(catalog.upcoming(days: 1, now: cutoff.addingTimeInterval(60), timeZone: seoul).isEmpty)

let spring = ConferenceDeadline(id: "full-paper", label: "Full paper",
                                date: "2027-03-15", time: "00:10", timezone: dst.identifier, type: .submission, isPrimary: true)
let dstCatalog = ConferenceShortcutCatalog(store: ConferenceStore(conferences: [
    conference("DST", 2027, [spring], source: URL(string: "file:///private/invalid")!)
]))
let springNow = try Date("2027-03-14T08:30:00Z", strategy: .iso8601)
precondition(dstCatalog.upcoming(days: 1, now: springNow, timeZone: dst).isEmpty)
let springText = dstCatalog.upcoming(days: 2, now: springNow, timeZone: dst)[0].text(now: springNow, timeZone: dst, korean: false)
precondition(springText.contains("D-1") && !springText.contains("file:") && springText.contains(link.absoluteString))
print("Dday shortcut catalog checks passed")
