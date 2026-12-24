import Foundation

private struct CheckFailure: Error, CustomStringConvertible {
    let description: String
}

@main
@MainActor
private enum WatchChecks {
    static func main() throws {
        try checkDailyCountdown()
        try checkAoEAndMidnight()
        try checkCalendarTimelines()
        try checkStateEncoding()
        try checkPersistentSynchronization()
        try checkInvalidStatePreservesCache()
        try checkUnavailableStorage()
        try checkDualStateCompatibility()
        try checkIndependentSelections()
        try checkInvalidSecondaryPreservesBoth()
        try checkRelevanceIntervals()
        try checkTimePrecisionChanges()
        try checkSameConferencePhases()
        try checkDateOnlyCalendarDay()
        print("PASS: 14 Watch checks (daily D-Day, AoE, DST, date-only events, phases, VoiceOver, payload validation, persistence, independent selections, legacy compatibility, stale updates and Smart Stack relevance)")
    }

    private static func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        guard condition() else { throw CheckFailure(description: message) }
    }

    private static func expectFailure(_ message: String, _ operation: () throws -> Void) throws {
        do {
            try operation()
        } catch {
            return
        }
        throw CheckFailure(description: message)
    }

    private static func date(_ value: String) -> Date {
        ISO8601DateFormatter().date(from: value)!
    }

    private static func calendar(_ zone: String = "Asia/Seoul") -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    private static func snapshot(
        title: String = "NAACL",
        deadline: Date = date("2026-11-20T11:59:00Z"),
        updatedAt: Date = date("2026-11-07T03:00:00Z"),
        deadlineText: String = "D-13",
        deadlineLabel: String = "Paper deadline",
        localDateText: String = "11월 20일 오후 8:59",
        sourceDateText: String = "2026-11-19 23:59 AoE"
    ) -> MobileWidgetDeadlineSnapshot {
        MobileWidgetDeadlineSnapshot(
            title: title,
            deadlineText: deadlineText,
            deadlineLabel: deadlineLabel,
            localDateText: localDateText,
            sourceDateText: sourceDateText,
            deadlineDate: deadline,
            updatedAt: updatedAt
        )
    }

    private static func state(_ snapshot: MobileWidgetDeadlineSnapshot?, revision: Int64 = 1) -> WatchDeadlineState {
        WatchDeadlineState(revision: revision, snapshot: snapshot, usesKorean: true)
    }

    private static func withStore(_ operation: (WatchDeadlineStore, UserDefaults) throws -> Void) throws {
        let suite = "dev.mindw.Dday.watch-checks.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        try operation(WatchDeadlineStore(defaults: defaults), defaults)
    }

    private static func checkDailyCountdown() throws {
        let now = date("2026-11-07T03:00:00Z")
        let chosen = state(snapshot(deadlineText: "H-2"))
        try expect(chosen.dayText(now: now, calendar: calendar()) == "D-13", "Watch must recalculate D-Day from the date")
        try expect(chosen.dayText(now: date("2026-11-20T01:00:00Z"), calendar: calendar()) == "D-Day", "Watch must show D-Day before today's deadline")
        try expect(chosen.dayText(now: date("2026-11-20T14:00:00Z"), calendar: calendar()) == "D-Day", "Watch must keep D-Day after today's deadline")
        try expect(chosen.dayText(now: date("2026-11-20T15:00:00Z"), calendar: calendar()) == "D+1", "Watch must advance after the local day ends")
        let nextYear = state(snapshot(deadline: date("2027-11-07T03:00:00Z")))
        try expect(nextYear.dayText(now: now, calendar: calendar()) == "D-365", "Three-digit countdown must remain complete")
        try expect(state(nil).dayText(now: now, calendar: calendar()) == "--", "Cleared selection must have no countdown")
    }

    private static func checkAoEAndMidnight() throws {
        let aoe = state(snapshot(deadline: date("2026-11-08T11:59:00Z"), sourceDateText: "2026-11-07 23:59 AoE"))
        try expect(aoe.dayText(now: date("2026-11-07T03:00:00Z"), calendar: calendar()) == "D-1", "AoE must use the absolute deadline in the user's timezone")
        try expect(aoe.dayText(now: date("2026-11-07T03:00:00Z"), calendar: calendar("Etc/GMT+12")) == "D-1", "AoE-local yesterday must count one day")
        try expect(aoe.dayText(now: date("2026-11-07T12:00:00Z"), calendar: calendar("Etc/GMT+12")) == "D-Day", "AoE-local deadline day must be D-Day")
        let chosen = state(snapshot())
        try expect(chosen.dayText(now: date("2026-11-07T14:59:59Z"), calendar: calendar()) == "D-13", "Countdown must remain stable before midnight")
        try expect(chosen.dayText(now: date("2026-11-07T15:00:00Z"), calendar: calendar()) == "D-12", "Countdown must change at local midnight")
    }

    private static func checkDateOnlyCalendarDay() throws {
        var event = snapshot(deadline: date("2026-11-08T11:59:00Z"), sourceDateText: "2026-11-07 AoE")
        let now = date("2026-11-07T03:00:00Z")
        try expect(state(event).dayText(now: now, calendar: calendar()) == "D-Day",
                   "A legacy date-only snapshot must retain the published day in Seoul")
        event.hasExactTime = false
        try expect(state(event).dayText(now: now, calendar: calendar("America/New_York")) == "D-1",
                   "A date-only snapshot must use the Watch calendar after a time zone change")
        try expect(state(event).dayText(now: date("2026-11-07T15:00:00Z"), calendar: calendar()) == "D+1",
                   "A date-only event must advance at local midnight")
        try expect(state(event).relevanceInterval(for: .main, now: now) == nil,
                   "Date-only events have no scheduled relevance window")
        let cutoff = date("2026-11-08T12:00:00Z")
        event.sourceDayEnd = cutoff
        let current = try WatchDeadlineState.decode(state(event).encoded())
        try expect(current.dayText(now: cutoff.addingTimeInterval(-1), calendar: calendar()) == "D-Day",
                   "An AoE submission remains due on the Watch")
        try expect(current.dayText(now: cutoff, calendar: calendar()) == "D+1", "Watch must expire at the cutoff")
        let dates = WatchDeadlineTimeline.timeline(now: now, snapshot: event, calendar: calendar()).dates
        try expect(dates.contains(cutoff) && dates == Array(Set(dates)).sorted(), "One chronologically ordered cutoff")
        let early = date("2026-10-01T04:00:00Z")
        let plan = WatchDeadlineTimeline.timeline(now: early, snapshot: event, calendar: calendar())
        try expect(plan.dates.last == cutoff && plan.nextRefresh == date("2026-10-07T15:00:00Z"),
                   "A distant cutoff must not postpone the seven-midnight refresh")
        event.sourceDayEnd = Date(timeIntervalSince1970: 253_402_300_800)
        try expectFailure("Reject out-of-range cutoff") { _ = try state(event).encoded() }
    }

    private static func checkSameConferencePhases() throws {
        var abstract = snapshot(title: "ACL", deadlineLabel: "Abstract Submission Deadline")
        var paper = snapshot(title: "ACL", deadlineLabel: "Full Paper Deadline")
        let legacy = WatchDeadlineState(revision: 1, snapshot: abstract, secondarySnapshot: paper, usesKorean: true)
        try expect(legacy.distinguishingPhase(for: .main) == "초록" &&
                   legacy.distinguishingPhase(for: .secondary) == "본문",
                   "Legacy English labels must still distinguish phases in Korean")
        abstract.phaseID = "abstract"
        paper.phaseID = "full-paper"
        let dual = WatchDeadlineState(revision: 2, snapshot: abstract, secondarySnapshot: paper, usesKorean: false)
        let received = try WatchDeadlineState.decode(dual.encoded())
        try expect(received.distinguishingPhase(for: .main) == "Abstract" &&
                   received.distinguishingPhase(for: .secondary) == "Paper",
                   "Both complication slots must show their own short phase after synchronization")
        try expect(received.accessibilityText(for: .secondary, day: "D-365") ==
                   "Second deadline, ACL, Full Paper Deadline, D-365",
                   "VoiceOver must include the slot, title, full phase and all digits")
        let other = WatchDeadlineState(revision: 3, snapshot: abstract, secondarySnapshot: snapshot(title: "ICML"), usesKorean: false)
        try expect(other.distinguishingPhase(for: .main) == nil && state(paper).distinguishingPhase(for: .main) == nil,
                   "Different conferences and single selections need no extra phase")
        let same = WatchDeadlineState(revision: 4, snapshot: paper, secondarySnapshot: paper, usesKorean: true)
        try expect(same.distinguishingPhase(for: .main) == "메인" && same.distinguishingPhase(for: .secondary) == "두 번째",
                   "Same-label items require distinct slot names")
        try withStore { store, _ in
            try store.save(legacy)
            let updated = try store.prepare(snapshot: abstract, secondarySnapshot: paper, usesKorean: true)
            try expect(updated?.snapshot?.phaseID == "abstract", "Adding phase metadata must refresh a cached Watch")
        }
    }

    private static func checkCalendarTimelines() throws {
        for (now, zone, firstMidnight, dayLength) in [
            ("2026-03-07T17:00:00Z", "America/New_York", "2026-03-08T05:00:00Z", 23.0),
            ("2026-10-31T16:00:00Z", "America/New_York", "2026-11-01T04:00:00Z", 25.0),
            ("2026-11-07T03:00:00Z", "Asia/Seoul", "2026-11-07T15:00:00Z", 24.0)
        ] {
            let localCalendar = calendar(zone)
            let dates = WatchDeadlineTimeline.timeline(now: date(now), calendar: localCalendar).dates
            try expect(dates.count == 8, "Timeline must contain now and seven following midnights")
            try expect(dates.first == date(now) && dates[1] == date(firstMidnight), "Timeline must begin now and refresh at the next local midnight")
            try expect(dates[2].timeIntervalSince(dates[1]) == dayLength * 3600, "Timeline must respect DST's actual day length")
            for index in 1..<dates.count {
                try expect(dates[index] > dates[index - 1], "Timeline entries must advance strictly")
                try expect(localCalendar.startOfDay(for: dates[index]) == dates[index], "Every future entry must be a calendar midnight")
            }
        }
        let midnight = date("2026-11-07T15:00:00Z")
        let dates = WatchDeadlineTimeline.timeline(now: midnight, calendar: calendar()).dates
        try expect(dates[1] == date("2026-11-08T15:00:00Z"), "Building at midnight must not duplicate the current entry")
    }

    private static func checkStateEncoding() throws {
        for original in [state(snapshot()), state(nil, revision: 2)] {
            let decoded = try WatchDeadlineState.decode(original.encoded())
            try expect(decoded == original, "Selected and cleared states must survive transport encoding")
        }
        try expectFailure("Malformed JSON must be rejected") {
            _ = try WatchDeadlineState.decode(Data("{broken".utf8))
        }
        try expectFailure("Oversized payload must be rejected") {
            _ = try WatchDeadlineState.decode(Data(repeating: 32, count: 65_537))
        }
        let invalidStates = [
            state(snapshot(), revision: 0),
            state(snapshot(title: "")),
            state(snapshot(title: String(repeating: "A", count: 4_097))),
            state(snapshot(sourceDateText: "")),
            state(snapshot(deadline: Date(timeIntervalSince1970: .infinity))),
            state(snapshot(deadline: Date(timeIntervalSince1970: 253_402_300_800)))
        ]
        for invalid in invalidStates {
            try expectFailure("Invalid state must not be encoded") { _ = try invalid.encoded() }
        }
        // A peer can bypass encoded(); decoding must validate independently.
        let invalidData = try JSONEncoder().encode(state(snapshot(), revision: -1))
        try expectFailure("Decoded states must validate their revision") {
            _ = try WatchDeadlineState.decode(invalidData)
        }
    }

    private static func checkPersistentSynchronization() throws {
        try withStore { store, defaults in
            let now = date("2026-11-07T03:00:00Z")
            let initialClear = try store.prepare(snapshot: nil, usesKorean: true, now: now)
            try expect(initialClear != nil && initialClear!.snapshot == nil, "A first sync without a selection must explicitly clear a previously paired Watch")
            let first = try store.prepare(snapshot: snapshot(), usesKorean: true, now: now)
            try expect(first != nil && store.load() == first && first!.revision > initialClear!.revision, "First selection must be persisted before transfer")
            let restarted = WatchDeadlineStore(defaults: defaults)
            let same = try restarted.prepare(
                snapshot: snapshot(updatedAt: now.addingTimeInterval(60), deadlineText: "D-12", localDateText: "Nov 20, 8:59 PM"),
                usesKorean: true, now: now.addingTimeInterval(60)
            )
            try expect(same == nil && restarted.load() == first, "Derived text and update time must not cause repeat transfers after restart")
            let changedDeadline = try restarted.prepare(
                snapshot: snapshot(deadline: date("2026-11-21T11:59:00Z")), usesKorean: true, now: now
            )
            try expect(changedDeadline != nil && changedDeadline!.revision > first!.revision, "A changed deadline must transfer even when its title is unchanged")
            let translated = try restarted.prepare(snapshot: snapshot(), usesKorean: false, now: now.addingTimeInterval(-60))
            try expect(translated != nil && translated!.revision > changedDeadline!.revision, "Language changes must advance revisions even when the clock moves backwards")
            let cleared = try restarted.prepare(snapshot: nil, usesKorean: false, now: now)
            try expect(cleared != nil && cleared!.snapshot == nil && cleared!.revision > translated!.revision, "Removing the selection must persist an explicit newer clear")
            let staleSaved = try restarted.save(first!)
            let duplicateSaved = try restarted.save(cleared!)
            try expect(!staleSaved && !duplicateSaved && restarted.load() == cleared, "Delayed and duplicate transfers must not restore a removed selection")
            let repeatClear = try restarted.prepare(snapshot: nil, usesKorean: false, now: now)
            try expect(repeatClear == nil, "An unchanged clear must not transfer again")
            let restored = try restarted.prepare(snapshot: snapshot(title: "ICLR"), usesKorean: false, now: now)
            try expect(restored?.snapshot?.title == "ICLR" && restored!.revision > cleared!.revision, "A new selection must replace the cleared state")
            let receiverSuite = "dev.mindw.Dday.watch-receiver.\(UUID().uuidString)"
            let receiverDefaults = UserDefaults(suiteName: receiverSuite)!
            defer { receiverDefaults.removePersistentDomain(forName: receiverSuite) }
            let receiver = WatchDeadlineStore(defaults: receiverDefaults)
            let received = try WatchDeadlineState.decode(restored!.encoded())
            let saved = try receiver.save(received)
            try expect(saved && receiver.load() == restored, "A fresh Watch must persist a received state")
        }
    }

    private static func checkInvalidStatePreservesCache() throws {
        try withStore { store, _ in
            let knownGood = state(snapshot(), revision: 10)
            _ = try store.save(knownGood)
            try expectFailure("Invalid newer state must not be saved") {
                _ = try store.save(state(snapshot(title: ""), revision: 11))
            }
            try expect(store.load() == knownGood, "Invalid transfer must leave the last valid offline state intact")
            try expectFailure("Invalid preparation must not overwrite the sender cache") {
                _ = try store.prepare(snapshot: snapshot(sourceDateText: ""), usesKorean: true)
            }
            try expectFailure("Invalid derived data must be rejected before semantic deduplication") {
                _ = try store.prepare(snapshot: snapshot(updatedAt: Date(timeIntervalSince1970: .infinity)), usesKorean: true)
            }
            try expect(store.load() == knownGood, "Rejected selection must preserve the existing persisted state")
        }
    }

    private static func checkUnavailableStorage() throws {
        let store = WatchDeadlineStore(defaults: nil)
        try expect(store.load() == nil, "Unavailable App Group must not manufacture a selection")
        try expectFailure("Unavailable App Group must report a failed write") {
            _ = try store.save(state(snapshot()))
        }
    }

    private static func checkDualStateCompatibility() throws {
        struct LegacyState: Codable, Equatable {
            let revision: Int64
            let snapshot: MobileWidgetDeadlineSnapshot?
            let usesKorean: Bool
        }
        let main = snapshot(title: "ACL")
        let second = snapshot(title: "ICML", deadline: date("2026-11-27T11:59:00Z"))
        let legacy = LegacyState(revision: 10, snapshot: main, usesKorean: true)
        let upgraded = try WatchDeadlineState.decode(JSONEncoder().encode(legacy))
        try expect(upgraded.snapshot == main && upgraded.secondarySnapshot == nil,
                   "Existing single selection must remain main when an older payload is read")
        let dual = WatchDeadlineState(revision: 10, snapshot: main, secondarySnapshot: second, usesKorean: true)
        let roundTrip = try WatchDeadlineState.decode(dual.encoded())
        try expect(roundTrip == dual, "Both slots must survive one encoded state")
        let oldReceiver = try JSONDecoder().decode(LegacyState.self, from: dual.encoded())
        try expect(oldReceiver == legacy, "An old Watch must ignore the second slot and retain the main deadline")
        let now = date("2026-11-07T03:00:00Z")
        try expect(dual.dayText(now: now, calendar: calendar()) == "D-13", "Second selection must not change main countdown")
        try expect(WatchDeadlineState.dayText(for: dual.secondarySnapshot, now: now, calendar: calendar()) == "D-20",
                   "Second countdown must use its own deadline")
        try expect(WatchDeadlineState.dayText(for: dual.secondarySnapshot, now: date("2026-11-07T15:00:00Z"), calendar: calendar()) == "D-19",
                   "Second countdown must advance at local midnight without phone synchronization")
    }

    private static func checkIndependentSelections() throws {
        try withStore { store, defaults in
            let now = date("2026-11-07T03:00:00Z")
            let main = snapshot(title: "ACL")
            let second = snapshot(title: "ICML")
            let first = try store.prepare(snapshot: main, usesKorean: true, now: now)!
            let added = try store.prepare(snapshot: main, secondarySnapshot: second, usesKorean: true, now: now)!
            try expect(added.snapshot == main && added.secondarySnapshot == second && added.revision > first.revision,
                       "Adding only a second selection must send a newer state without replacing main")
            let restart = WatchDeadlineStore(defaults: defaults)
            let derivedSecond = snapshot(title: "ICML", updatedAt: now.addingTimeInterval(60), deadlineText: "D-12", localDateText: "Nov 20")
            let duplicate = try restart.prepare(snapshot: main, secondarySnapshot: derivedSecond, usesKorean: true, now: now)
            try expect(duplicate == nil && restart.load() == added,
                       "Second derived text must not generate duplicate transfers after restart")
            let newSecond = snapshot(title: "ICML", deadline: date("2026-11-27T11:59:00Z"))
            let changed = try restart.prepare(snapshot: main, secondarySnapshot: newSecond, usesKorean: true, now: now)!
            try expect(changed.snapshot == main && changed.secondarySnapshot == newSecond && changed.revision > added.revision,
                       "A second-only date change must be synchronized")
            let removedSecond = try restart.prepare(snapshot: main, usesKorean: true, now: now)!
            try expect(removedSecond.snapshot == main && removedSecond.secondarySnapshot == nil,
                       "Removing second must preserve main")
            let restored = try restart.prepare(snapshot: main, secondarySnapshot: newSecond, usesKorean: true, now: now)!
            let removedMain = try restart.prepare(snapshot: nil, secondarySnapshot: newSecond, usesKorean: true, now: now)!
            try expect(removedMain.snapshot == nil && removedMain.secondarySnapshot == newSecond,
                       "Removing main must not move or remove the second slot")
            let staleSaved = try restart.save(restored)
            try expect(!staleSaved && restart.load() == removedMain,
                       "A stale dual state must not restore a removed slot")
            let receiverSuite = "dev.mindw.Dday.dual-watch-receiver.\(UUID().uuidString)"
            let receiverDefaults = UserDefaults(suiteName: receiverSuite)!
            defer { receiverDefaults.removePersistentDomain(forName: receiverSuite) }
            let receiver = WatchDeadlineStore(defaults: receiverDefaults)
            _ = try receiver.save(WatchDeadlineState.decode(changed.encoded()))
            try expect(receiver.load() == changed, "A Watch receiver must persist both selections in one revision")
        }
    }

    private static func checkRelevanceIntervals() throws {
        let now = date("2026-03-07T03:00:00Z")
        let firstDate = date("2026-03-08T12:00:00Z")
        let secondDate = date("2026-03-09T11:59:00Z")
        var main = snapshot(deadline: firstDate)
        var second = snapshot(title: "ICML", deadline: secondDate)
        main.hasExactTime = true
        second.hasExactTime = true
        let dual = WatchDeadlineState(revision: 1, snapshot: main, secondarySnapshot: second, usesKorean: true)
        let received = try WatchDeadlineState.decode(dual.encoded())
        try expect(received.relevanceInterval(for: .main, now: now) ==
                   DateInterval(start: date("2026-03-07T12:00:00Z"), end: firstDate),
                   "The scheduled interval must cover precisely 24 hours across DST")
        try expect(received.relevanceInterval(for: .main, now: firstDate.addingTimeInterval(-1))?.end == firstDate,
                   "An ongoing relevance window must include the last second")
        try expect(received.relevanceInterval(for: .main, now: firstDate) == nil &&
                   received.relevanceInterval(for: .secondary, now: firstDate)?.end == secondDate,
                   "A main deadline ending must leave the later secondary suggestion intact")
        let secondOnly = WatchDeadlineState(revision: 2, snapshot: nil, secondarySnapshot: second, usesKorean: true)
        try expect(secondOnly.relevanceInterval(for: .main, now: now) == nil &&
                   secondOnly.relevanceInterval(for: .secondary, now: now)?.end == secondDate,
                   "A secondary-only suggestion must keep its configured slot")
        try expect(state(nil).relevanceInterval(for: .main, now: now) == nil &&
                   secondOnly.relevanceInterval(for: .secondary, now: secondDate.addingTimeInterval(1)) == nil,
                   "Cleared and expired selections must provide no suggestion")
    }

    private static func checkTimePrecisionChanges() throws {
        try withStore { store, _ in
            let now = date("2026-11-07T03:00:00Z")
            var selected = snapshot()
            let legacy = try WatchDeadlineState.decode(state(selected).encoded())
            try expect(legacy.snapshot?.hasExactTime == nil &&
                       legacy.relevanceInterval(for: .main, now: now) == nil,
                       "Legacy data cannot establish an exact time from the displayed 23:59")
            try store.save(legacy)
            selected.hasExactTime = true
            let confirmed = try store.prepare(snapshot: selected, usesKorean: true, now: now)
            try expect(confirmed?.relevanceInterval(for: .main, now: now)?.end == selected.deadlineDate &&
                       confirmed?.snapshot?.refreshed(now: now).hasExactTime == true,
                       "Confirming an identical 23:59 time must propagate and survive refresh")
            selected.hasExactTime = false
            let unconfirmed = try store.prepare(snapshot: selected, usesKorean: true, now: now)
            try expect(unconfirmed?.snapshot?.hasExactTime == false &&
                       unconfirmed?.relevanceInterval(for: .main, now: now) == nil &&
                       unconfirmed?.dayText(now: now, calendar: calendar()) == "D-13",
                       "Withdrawing an exact time must remove relevance without losing D-Day")
        }
    }

    private static func checkInvalidSecondaryPreservesBoth() throws {
        try withStore { store, _ in
            let good = WatchDeadlineState(
                revision: 10, snapshot: snapshot(title: "ACL"), secondarySnapshot: snapshot(title: "ICML"), usesKorean: true
            )
            _ = try store.save(good)
            for invalid in [snapshot(title: ""), snapshot(sourceDateText: ""), snapshot(updatedAt: Date(timeIntervalSince1970: .infinity))] {
                try expectFailure("Invalid secondary snapshot must not replace either valid slot") {
                    _ = try store.prepare(snapshot: good.snapshot, secondarySnapshot: invalid, usesKorean: true)
                }
            }
            let invalid = WatchDeadlineState(revision: 11, snapshot: nil, secondarySnapshot: snapshot(title: ""), usesKorean: true)
            try expectFailure("Secondary must validate even with no main selection") { _ = try invalid.encoded() }
            let bypassedValidation = try JSONEncoder().encode(invalid)
            try expectFailure("An incoming peer cannot bypass secondary validation") {
                _ = try WatchDeadlineState.decode(bypassedValidation)
            }
            try expect(store.load() == good, "Rejected second selection must preserve both cached deadlines")
        }
    }
}
