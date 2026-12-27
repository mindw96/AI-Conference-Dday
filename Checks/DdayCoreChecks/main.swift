import DdayCore
import Foundation

enum DdayCoreChecks {
    static func run() throws {
        try checkFutureDeadlineUsesDMinusFormat()
        try checkSameLocalDeadlineDayUsesDDayFormat()
        try checkSameLocalDeadlineDayUsesHourCountdown()
        try checkSameLocalDeadlineDayUsesMinuteCountdown()
        try checkPastDeadlineUsesDPlusFormat()
        try checkInvalidDeadlineDateIsRejected()
        try checkInvalidDeadlineTimeIsRejected()
        try checkMalformedDeadlineComponentsAreRejected()
        try checkLeapDayAndDefaultTimeRemainSupported()
        try checkDateOnlyDisplay()
        try checkInvalidDeadlineTimezoneIsRejected()
        try checkInvalidStoredUserDeadlineTimezoneIsMigrated()
        try checkUserDeadlineEditing()
        try checkMenuBarGlassAppearancePersists()
        try checkAoEMapsToUTCMinusTwelve()
        try checkAoEDeadlineUsesLocalDisplayTimezone()
        try checkLiveDeadlines()
        try checkConferenceCalendarDays()
        try checkConferenceCalendarFilter()
        try checkWidgetTimelineSkipsDistantAndEmptyDeadlines()
        try checkWidgetTimelineSchedulesVisibleTransitions()
        try checkWidgetTimelineEntryCountIsBounded()
        try checkWidgetTimelineSchedulesNextDailyRefresh()
        try checkDefaultConferenceDataURLUsesCurrentRepository()
        try checkLoadsConferenceJSON()
        try checkLoadsConferenceJSONFromData()
        try checkUnknownConferenceDataValuesUseFallbacks()
        try checkInvalidConferenceDataIsRejected()
        try checkPreferredConferenceData()
        try checkLoadsProjectConferenceData()
        try checkBundledMacConferenceDataMatchesPublicData()
        try checkBundledAndroidConferenceDataMatchesPublicData()

        print("DdayCoreChecks passed")
    }

    private static func checkFutureDeadlineUsesDMinusFormat() throws {
        let deadline = ConferenceDeadline(
            id: "paper",
            label: "Paper Deadline",
            date: "2026-05-30",
            time: "23:59",
            timezone: "UTC",
            type: .submission,
            isPrimary: true
        )
        let now = try require(ISO8601DateFormatter().date(from: "2026-05-27T12:00:00Z"))

        let display = try DeadlineCalculator().display(
            for: deadline,
            now: now,
            displayTimeZone: TimeZone(secondsFromGMT: 0)!
        )

        try expect(display.text == "D-3", "expected D-3, got \(display.text)")
        try expect(display.days == 3, "expected 3 days, got \(display.days)")
    }

    private static func checkSameLocalDeadlineDayUsesDDayFormat() throws {
        let deadline = ConferenceDeadline(
            id: "paper",
            label: "Paper Deadline",
            date: "2026-05-27",
            time: "23:59",
            timezone: "UTC",
            type: .submission,
            isPrimary: true
        )
        let now = try require(ISO8601DateFormatter().date(from: "2026-05-27T12:00:00Z"))

        let display = try DeadlineCalculator().display(
            for: deadline,
            now: now,
            displayTimeZone: TimeZone(secondsFromGMT: 0)!
        )

        try expect(display.text == "H-12", "expected H-12, got \(display.text)")
        try expect(display.days == 0, "expected 0 days, got \(display.days)")
    }

    private static func checkSameLocalDeadlineDayUsesHourCountdown() throws {
        let deadline = ConferenceDeadline(
            id: "paper",
            label: "Paper Deadline",
            date: "2026-05-27",
            time: "23:59",
            timezone: "UTC",
            type: .submission,
            isPrimary: true
        )
        let timezone = TimeZone(secondsFromGMT: 0)!

        let h24Now = try require(ISO8601DateFormatter().date(from: "2026-05-27T00:00:00Z"))
        let h10Now = try require(ISO8601DateFormatter().date(from: "2026-05-27T14:00:00Z"))

        let h24Display = try DeadlineCalculator().display(
            for: deadline,
            now: h24Now,
            displayTimeZone: timezone
        )
        let h10Display = try DeadlineCalculator().display(
            for: deadline,
            now: h10Now,
            displayTimeZone: timezone
        )

        try expect(h24Display.text == "H-24", "expected H-24, got \(h24Display.text)")
        try expect(h10Display.text == "H-10", "expected H-10, got \(h10Display.text)")
    }

    private static func checkSameLocalDeadlineDayUsesMinuteCountdown() throws {
        let deadline = ConferenceDeadline(
            id: "paper",
            label: "Paper Deadline",
            date: "2026-05-27",
            time: "23:59",
            timezone: "UTC",
            type: .submission,
            isPrimary: true
        )
        let timezone = TimeZone(secondsFromGMT: 0)!

        let m59Now = try require(ISO8601DateFormatter().date(from: "2026-05-27T23:00:00Z"))
        let m10Now = try require(ISO8601DateFormatter().date(from: "2026-05-27T23:49:00Z"))
        let m1Now = try require(ISO8601DateFormatter().date(from: "2026-05-27T23:58:01Z"))

        let m59Display = try DeadlineCalculator().display(
            for: deadline,
            now: m59Now,
            displayTimeZone: timezone
        )
        let m10Display = try DeadlineCalculator().display(
            for: deadline,
            now: m10Now,
            displayTimeZone: timezone
        )
        let m1Display = try DeadlineCalculator().display(
            for: deadline,
            now: m1Now,
            displayTimeZone: timezone
        )

        try expect(m59Display.text == "M-59", "expected M-59, got \(m59Display.text)")
        try expect(m10Display.text == "M-10", "expected M-10, got \(m10Display.text)")
        try expect(m1Display.text == "M-1", "expected M-1, got \(m1Display.text)")
    }

    private static func checkPastDeadlineUsesDPlusFormat() throws {
        let deadline = ConferenceDeadline(
            id: "paper",
            label: "Paper Deadline",
            date: "2026-05-20",
            time: "23:59",
            timezone: "UTC",
            type: .submission,
            isPrimary: true
        )
        let now = try require(ISO8601DateFormatter().date(from: "2026-05-27T12:00:00Z"))

        let display = try DeadlineCalculator().display(
            for: deadline,
            now: now,
            displayTimeZone: TimeZone(secondsFromGMT: 0)!
        )

        try expect(display.text == "D+7", "expected D+7, got \(display.text)")
        try expect(display.days == -7, "expected -7 days, got \(display.days)")
    }

    private static func checkInvalidDeadlineDateIsRejected() throws {
        let deadline = ConferenceDeadline(
            id: "paper",
            label: "Paper Deadline",
            date: "2026-13-01",
            time: "23:59",
            timezone: "UTC",
            type: .submission,
            isPrimary: true
        )

        do {
            _ = try DeadlineCalculator().date(for: deadline)
            throw CheckError("invalid date should be rejected")
        } catch DeadlineCalculationError.invalidDate {
            return
        }
    }

    private static func checkInvalidDeadlineTimeIsRejected() throws {
        let deadline = ConferenceDeadline(
            id: "paper",
            label: "Paper Deadline",
            date: "2026-05-27",
            time: "25:99",
            timezone: "UTC",
            type: .submission,
            isPrimary: true
        )

        do {
            _ = try DeadlineCalculator().date(for: deadline)
            throw CheckError("invalid time should be rejected")
        } catch DeadlineCalculationError.invalidTime {
            return
        }
    }

    private static func checkInvalidDeadlineTimezoneIsRejected() throws {
        let deadline = ConferenceDeadline(
            id: "paper",
            label: "Paper Deadline",
            date: "2026-05-27",
            time: "23:59",
            timezone: "Not/A-TimeZone",
            type: .submission,
            isPrimary: true
        )

        do {
            _ = try DeadlineCalculator().date(for: deadline)
            throw CheckError("invalid timezone should be rejected")
        } catch DeadlineCalculationError.invalidTimeZone {
            return
        }
    }

    private static func checkMalformedDeadlineComponentsAreRejected() throws {
        let invalidDates = [
            "2026-extra-05-27", "2026--05-27", "-2026-05-27", "2026-5-27",
            "2026-05-27-", "2026-02-29", "2026-04-31", "0000-05-27"
        ]
        let invalidTimes = ["12:bad:30", "12::30", ":12:30", "12:30:", "1:30", "+1:30"]
        for date in invalidDates {
            let deadline = ConferenceDeadline(
                id: "paper", label: "Paper", date: date, time: "12:30",
                timezone: "UTC", type: .submission, isPrimary: true
            )
            do {
                _ = try DeadlineCalculator().date(for: deadline)
                throw CheckError("malformed date was accepted: \(date)")
            } catch DeadlineCalculationError.invalidDate { }
        }
        for time in invalidTimes {
            let deadline = ConferenceDeadline(
                id: "paper", label: "Paper", date: "2026-05-27", time: time,
                timezone: "UTC", type: .submission, isPrimary: true
            )
            do {
                _ = try DeadlineCalculator().date(for: deadline)
                throw CheckError("malformed time was accepted: \(time)")
            } catch DeadlineCalculationError.invalidTime { }
        }
    }

    private static func checkLeapDayAndDefaultTimeRemainSupported() throws {
        let deadline = ConferenceDeadline(
            id: "paper", label: "Paper", date: "2028-02-29", time: nil,
            timezone: "AoE", type: .submission, isPrimary: true
        )
        let actual = try DeadlineCalculator().date(for: deadline)
        let expected = try require(ISO8601DateFormatter().date(from: "2028-03-01T11:59:00Z"))
        try expect(actual == expected, "leap days and the default 23:59 AoE time must remain supported")
    }

    private static func checkDateOnlyDisplay() throws {
        let calculator = DeadlineCalculator()
        let seoul = try require(TimeZone(identifier: "Asia/Seoul"))
        let midnight = try Date("2026-12-30T00:00:00+09:00", strategy: .iso8601)
        let end = try Date("2026-12-31T21:00:00+09:00", strategy: .iso8601)
        func event(_ kind: DeadlineKind, day: String = "2026-12-30", zone: String = "AoE") -> ConferenceDeadline {
            ConferenceDeadline(id: "full-paper", label: "ICME 2027", date: day, time: nil,
                               timezone: zone, type: kind, isPrimary: true)
        }
        for kind in [DeadlineKind.submission, .abstract, .supplementary, .cameraReady] {
            for (hour, minute, days, text) in [(-1, 0, 1, "D-1"), (12, 0, 0, "D-Day"),
                                               (24, 0, 0, "D-Day"), (33, 0, 0, "D-Day"),
                                               (44, 59, 0, "D-Day"), (45, 0, -1, "D+1"), (48, 0, -2, "D+2")] {
                let now = midnight.addingTimeInterval(TimeInterval(hour * 3600 + minute * 60))
                let result = try calculator.display(for: event(kind), now: now, displayTimeZone: seoul)
                var local = Calendar(identifier: .gregorian)
                local.timeZone = seoul
                try expect(local.isDate(result.deadlineDate, inSameDayAs: midnight), "Preserve ICME's announced day")
                try expect(result.text == text && result.days == days, "Wrong ICME day at \(now)")
                try expect(result.remainingSeconds == end.timeIntervalSince(now), "ICME AoE cutoff must be 21:00 KST")
            }
        }
        try expect(event(.submission).timeStatus(korean: true) == "시각 미공개", "Do not invent a clock time")
        for kind in [DeadlineKind.notification, .conferenceStart, .conferenceEnd] {
            let localEnd = midnight.addingTimeInterval(86400)
            let before = try calculator.display(for: event(kind), now: localEnd.addingTimeInterval(-1), displayTimeZone: seoul)
            let after = try calculator.display(for: event(kind), now: localEnd, displayTimeZone: seoul)
            try expect(before.remainingSeconds == 1 && before.text == "D-Day", "Keep local end for \(kind)")
            try expect(after.remainingSeconds == 0 && after.text == "D+1", "Non-submission cutoff must be next midnight")
        }
        for zone in [TimeZone.gmt, try calculator.resolvedTimeZone("AoE"), try calculator.resolvedTimeZone("America/Los_Angeles")] {
            let before = try calculator.display(for: event(.submission), now: end.addingTimeInterval(-1), displayTimeZone: zone)
            let after = try calculator.display(for: event(.submission), now: end, displayTimeZone: zone)
            try expect(before.days == 0 && before.remainingSeconds == 1 && after.days == -1 && after.remainingSeconds == 0,
                       "Wrong AoE boundary in \(zone)")
        }
        let west = try calculator.resolvedTimeZone("America/Los_Angeles")
        for (day, cutoff) in [("2027-03-14", "2027-03-15T07:00:00Z"), ("2027-11-07", "2027-11-08T08:00:00Z")] {
            let lastSecond = try Date(cutoff, strategy: .iso8601).addingTimeInterval(-1)
            for (source, viewer) in [("UTC", west), (west.identifier, TimeZone.gmt)] {
                let display = try calculator.display(for: event(.abstract, day: day, zone: source), now: lastSecond, displayTimeZone: viewer)
                try expect(display.remainingSeconds == 1 && display.days == 0, "Choose the later actual midnight across DST")
            }
        }
    }

    private static func checkLiveDeadlines() throws {
        func deadline(time: String?, kind: DeadlineKind = .submission, date: String = "2027-01-22",
                      zone: String = "AoE") -> ConferenceDeadline {
            ConferenceDeadline(id: "full-paper", label: "Submission", date: date, time: time,
                               timezone: zone, type: kind, isPrimary: true)
        }
        let plan = try require(LiveDeadlinePlan(deadline(time: "23:59")))
        let start = try require(ISO8601DateFormatter().date(from: "2027-01-23T18:59:00+09:00"))
        try expect(plan.start == start, "AoE crosses into the next day in Seoul")
        try expect(plan.phase(at: start.addingTimeInterval(-1)) == .scheduled, "not yet live")
        try expect(plan.phase(at: start) == .live, "start is inclusive")
        try expect(plan.phase(at: start.addingTimeInterval(7199)) == .live, "last second")
        try expect(plan.phase(at: start.addingTimeInterval(7200)) == .ended, "end is exclusive")
        try expect(LiveDeadlinePlan(deadline(time: nil)) == nil, "unpublished time must not default to 23:59")
        try expect(LiveDeadlinePlan(deadline(time: "99:00")) == nil, "invalid time")
        try expect(LiveDeadlinePlan(deadline(time: "23:59", kind: .notification)) == nil, "results are not a submission")
        let spring = try require(LiveDeadlinePlan(deadline(time: "03:30", date: "2027-03-14", zone: "America/New_York")))
        let beforeDST = try require(ISO8601DateFormatter().date(from: "2027-03-14T00:30:00-05:00"))
        try expect(spring.start == beforeDST, "use two elapsed hours across a DST jump")
        let key = LiveDeadlineKey("ACL 2027 & #2", "A+B?=&/한글")
        let link = try require(key.link())
        try expect(LiveDeadlineKey(link: link) == key, "activity link roundtrip")
        let external = try require(URL(string: "https://deadline?conference=a&deadline=b"))
        try expect(LiveDeadlineKey(link: external) == nil, "ignore unrelated links")
        let missing = ConferenceStore(conferences: [])
        try expect(key.resolve(in: missing) == nil, "cannot start from an unknown link")
    }

    private static func checkConferenceCalendarDays() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try require(TimeZone(identifier: "Asia/Seoul"))
        func day(_ month: Int, _ day: Int) throws -> Date {
            try require(calendar.date(from: DateComponents(year: 2028, month: month, day: day, hour: 12)))
        }
        func event(_ id: String, _ date: String, _ kind: DeadlineKind) -> ConferenceDeadline {
            ConferenceDeadline(
                id: id, label: id, date: date, time: nil,
                timezone: kind == .submission ? "AoE" : "America/Los_Angeles",
                type: kind, isPrimary: kind == .submission
            )
        }
        let url = try require(URL(string: "https://example.com"))
        let conference = Conference(
            id: "test-2028", name: "Test", fullName: "Test Conference", year: 2028,
            field: ["testing"], subcategory: .ml, location: "Los Angeles", websiteUrl: url,
            sourceUrl: url, sourceCheckedAt: "2027-12-01", timezone: "AoE",
            deadlines: [
                event("paper", "2028-02-29", .submission),
                event("conference-start", "2028-02-28", .conferenceStart),
                event("conference-end", "2028-03-02", .conferenceEnd),
                event("satellite-start", "2028-03-04", .conferenceStart)
            ]
        )
        let index = ConferenceCalendarIndex(conferences: [conference], calendar: calendar)
        let first = index.events(on: try day(2, 28))
        try expect(first.count == 1 && first[0].isAllDay && !first[0].isOngoing, "opening day must use the venue date")
        let leapDay = index.events(on: try day(2, 29))
        try expect(leapDay.map { $0.deadline.id } == ["paper", "conference-start"] && leapDay[1].isOngoing,
                   "date-only deadlines must share their published day with ongoing events")
        let march = index.events(on: try day(3, 1))
        try expect(march.count == 1 && march[0].isOngoing, "an unpublished AoE time must not shift to the next day")
        let opening = try require(first.first?.deadline)
        let openingDisplay = try DeadlineCalculator().display(for: opening, now: day(2, 28), displayTimeZone: calendar.timeZone)
        try expect(openingDisplay.text == "D-Day" && opening.timeStatus(korean: false) == "All day",
                   "all-day conference dates and countdowns must agree")
        let entry = ConferenceShortcutEntry(conference: conference, deadline: opening)
        try expect(entry.phase(korean: true) == "학회 시작" && entry.phase(korean: false) == opening.label,
                   "the conference phase must use the requested language")
        let end = index.events(on: try day(3, 2))
        try expect(end.map { $0.deadline.id } == ["conference-end"] && !end[0].isOngoing, "last day must have one closing event")
        let after = index.events(on: try day(3, 5))
        try expect(after.isEmpty, "an unpaired satellite start must not create an ongoing event")
    }

    private static func checkConferenceCalendarFilter() throws {
        let url = try require(URL(string: "https://example.com"))
        func conference(_ id: String, _ name: String, _ year: Int) -> Conference {
            Conference(
                id: id, name: name, fullName: name, year: year, field: ["testing"], subcategory: .ml,
                location: "Online", websiteUrl: url, sourceUrl: url, sourceCheckedAt: "2026-12-01",
                timezone: "UTC", deadlines: []
            )
        }
        let acl = conference("acl-2027", "ACL", 2027)
        let icml = conference("icml-2027", "ICML", 2027)
        let naacl = conference("naacl-2027", "NAACL", 2027)
        let nextACL = conference("acl-2028", "ACL", 2028)
        let catalog = [acl, icml, naacl, nextACL]
        let all = ConferenceCalendarFilter.all
        let aclOnly = all.toggling("ACL")
        let both = aclOnly.toggling("ICML")
        let none = aclOnly.toggling("ACL")

        try expect(all.applying(to: catalog) == catalog, "all conferences must include new catalog entries")
        try expect(aclOnly.applying(to: catalog) == [acl, nextACL], "ACL must include all editions and exclude NAACL")
        try expect(both.applying(to: catalog) == [acl, icml, nextACL], "multiple selections must preserve catalog order")
        try expect(none.applying(to: catalog).isEmpty, "deselecting the last series must leave the calendar empty")
        for selection in [all, both, none] {
            try expect(ConferenceCalendarFilter(rawValue: selection.rawValue) == selection, "calendar filter must survive a relaunch")
        }
    }

    private static func checkInvalidStoredUserDeadlineTimezoneIsMigrated() throws {
        let suiteName = "DdayCoreChecks-\(UUID().uuidString)"
        let defaults = try require(UserDefaults(suiteName: suiteName))
        defer {
            defaults.removePersistentDomain(forName: suiteName)
        }

        let store = UserDeadlineStore(defaults: defaults)
        store.deadlines = [
            UserDeadline(
                id: "legacy",
                name: "Legacy D-Day",
                label: "Deadline",
                date: "2026-08-01",
                time: "12:00",
                timezone: "Not/A-TimeZone",
                createdAt: Date(timeIntervalSince1970: 0)
            )
        ]

        let migrated = try require(store.deadlines.first)
        try expect(
            migrated.timezone == TimeZone.current.identifier,
            "invalid stored timezone should migrate to the current timezone"
        )

        let reloaded = UserDeadlineStore(defaults: defaults)
        try expect(
            reloaded.deadlines.first?.timezone == TimeZone.current.identifier,
            "migrated timezone should be persisted"
        )
    }

    private static func checkUserDeadlineEditing() throws {
        let suite = "DdayCoreChecks-\(UUID().uuidString)"
        let defaults = try require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let old = #"[{"id":"first","name":"Draft","label":"Review","date":"2027-01-01","time":"12:00","timezone":"UTC","createdAt":0}]"#
        defaults.set(Data(old.utf8), forKey: "userDeadlines")
        let store = UserDeadlineStore(defaults: defaults)
        let original = try require(store.deadline(id: "first"))
        try expect(original.url == nil && original.note == nil, "Read existing personal deadlines")
        let url = try require(UserDeadline.webURL(" https://example.org/call?id=42 "))
        for unsafe in ["file:///tmp/example", "https:///empty", "https://user:pw@example.org", "http://bad host"] {
            try expect(UserDeadline.webURL(unsafe) == nil, "Reject invalid personal URLs")
        }
        let edited = UserDeadline(id: original.id, name: "New draft", label: "Review", date: "2027-01-02",
                                  time: nil, timezone: "AoE", createdAt: .now, url: url, note: "Private")
        try expect(store.update(edited), "An edit must find the existing item")
        let saved = try require(UserDeadlineStore(defaults: defaults).deadline(id: original.id))
        try expect(saved.createdAt == original.createdAt && saved.name == edited.name && saved.time == nil &&
                   saved.url == url && saved.note == edited.note, "Editing preserves creation and optional fields")
        store.remove(id: original.id)
        try expect(!store.update(edited) && store.deadlines.isEmpty, "Never resurrect deleted drafts")
    }

    private static func checkMenuBarGlassAppearancePersists() throws {
        let suiteName = "DdayCoreChecks-\(UUID().uuidString)"
        let defaults = try require(UserDefaults(suiteName: suiteName))
        defer {
            defaults.removePersistentDomain(forName: suiteName)
        }

        let settings = SettingsStore(defaults: defaults)
        try expect(
            settings.menuBarGlassAppearance == .standard,
            "glass appearance should use the standard defaults when unset"
        )

        let customized = MenuBarGlassAppearance(
            backgroundRGB: DdayRGBColor(red: -10, green: 120, blue: 300),
            textRGB: DdayRGBColor(red: 220, green: 230, blue: 240),
            usesAutomaticTextColor: false
        )
        settings.menuBarVisualStyle = .glass
        settings.menuBarGlassAppearance = customized

        let reloaded = SettingsStore(defaults: defaults)
        try expect(
            reloaded.menuBarVisualStyle == .glass,
            "glass visual style should persist"
        )
        try expect(
            reloaded.menuBarGlassAppearance == customized,
            "glass RGB appearance should persist"
        )
        try expect(
            reloaded.menuBarGlassAppearance.backgroundRGB
                == DdayRGBColor(red: 0, green: 120, blue: 255),
            "glass RGB values should be clamped to 0...255"
        )
    }

    private static func checkAoEMapsToUTCMinusTwelve() throws {
        let timezone = try DeadlineCalculator().resolvedTimeZone("AoE")

        try expect(
            timezone.secondsFromGMT() == -12 * 60 * 60,
            "expected AoE to map to UTC-12"
        )
    }

    private static func checkAoEDeadlineUsesLocalDisplayTimezone() throws {
        let deadline = ConferenceDeadline(
            id: "full-paper",
            label: "Full Papers Due",
            date: "2026-07-28",
            time: "23:59",
            timezone: "AoE",
            type: .submission,
            isPrimary: true
        )
        let now = try require(ISO8601DateFormatter().date(from: "2026-07-28T00:00:00Z"))
        let korea = try require(TimeZone(identifier: "Asia/Seoul"))

        let display = try DeadlineCalculator().display(
            for: deadline,
            now: now,
            displayTimeZone: korea
        )

        try expect(display.text == "D-1", "expected D-1 in Asia/Seoul, got \(display.text)")
    }

    private static func checkWidgetTimelineSkipsDistantAndEmptyDeadlines() throws {
        let calendar = utcCalendar()
        let now = try require(ISO8601DateFormatter().date(from: "2026-07-01T12:00:00Z"))
        let deadline = try require(ISO8601DateFormatter().date(from: "2026-07-03T23:59:00Z"))

        let distantDates = DeadlineTimelinePlanner.entryDates(
            now: now,
            deadline: deadline,
            shouldScheduleCountdown: true,
            calendar: calendar
        )
        let emptyDates = DeadlineTimelinePlanner.entryDates(
            now: now,
            deadline: deadline,
            shouldScheduleCountdown: false,
            calendar: calendar
        )

        try expect(distantDates == [now], "distant deadlines should use the daily refresh only")
        try expect(emptyDates == [now], "empty widget snapshots should not schedule countdown entries")
    }

    private static func checkWidgetTimelineSchedulesVisibleTransitions() throws {
        let calendar = utcCalendar()
        let now = try require(ISO8601DateFormatter().date(from: "2026-07-01T23:50:00Z"))
        let midnight = try require(ISO8601DateFormatter().date(from: "2026-07-02T00:00:00Z"))
        let firstMinuteTransition = try require(
            ISO8601DateFormatter().date(from: "2026-07-02T00:01:00Z")
        )
        let deadline = try require(ISO8601DateFormatter().date(from: "2026-07-02T01:00:00Z"))

        let dates = DeadlineTimelinePlanner.entryDates(
            now: now,
            deadline: deadline,
            shouldScheduleCountdown: true,
            calendar: calendar
        )

        try expect(dates.first == now, "widget timeline should start immediately")
        try expect(dates.contains(midnight), "widget timeline should refresh at the deadline day boundary")
        try expect(
            dates.contains(firstMinuteTransition),
            "widget timeline should include the H-1 to M-59 transition"
        )
        try expect(dates.last == deadline, "widget timeline should include the exact deadline")
        try expect(
            zip(dates, dates.dropFirst()).allSatisfy(<),
            "widget timeline entries should be strictly increasing"
        )
    }

    private static func checkWidgetTimelineEntryCountIsBounded() throws {
        let calendar = utcCalendar()
        let now = try require(ISO8601DateFormatter().date(from: "2026-07-02T00:00:00Z"))
        let deadline = try require(ISO8601DateFormatter().date(from: "2026-07-02T23:59:00Z"))

        let dates = DeadlineTimelinePlanner.entryDates(
            now: now,
            deadline: deadline,
            shouldScheduleCountdown: true,
            calendar: calendar
        )

        try expect(
            dates.count <= DeadlineTimelinePlanner.maximumEntryCount,
            "widget timeline should respect the entry limit"
        )
        try expect(dates.last == deadline, "bounded widget timeline should preserve the exact deadline")
    }

    private static func checkWidgetTimelineSchedulesNextDailyRefresh() throws {
        let calendar = utcCalendar()
        let now = try require(ISO8601DateFormatter().date(from: "2026-07-01T23:59:00Z"))
        let expected = try require(ISO8601DateFormatter().date(from: "2026-07-02T00:05:00Z"))

        let nextRefresh = DeadlineTimelinePlanner.nextDailyRefresh(
            after: now,
            calendar: calendar
        )

        try expect(nextRefresh == expected, "widget should schedule its next daily refresh at 00:05")
    }

    private static func checkDefaultConferenceDataURLUsesCurrentRepository() throws {
        try expect(
            ConferenceDataUpdater.defaultRemoteURL.absoluteString
                == "https://raw.githubusercontent.com/mindw96/AI-Conference-Dday/main/data/conferences.json",
            "default conference data URL must use the current repository name"
        )
    }

    private static func checkLoadsConferenceJSON() throws {
        let url = try require(Bundle.module.url(forResource: "conferences-fixture", withExtension: "json"))
        let store = try ConferenceStore.load(from: url)

        try expect(store.conferences.count == 1, "expected one fixture conference")
        try expect(store.conferences.first?.id == "testconf-2026", "unexpected conference id")
        try expect(store.conferences.first?.subcategory == .ml, "unexpected fixture subcategory")
        try expect(store.conferences.first?.primaryDeadline?.id == "full-paper", "unexpected primary deadline")
    }

    private static func checkLoadsConferenceJSONFromData() throws {
        let url = try require(Bundle.module.url(forResource: "conferences-fixture", withExtension: "json"))
        let data = try Data(contentsOf: url)
        let store = try ConferenceStore.load(from: data)

        try expect(store.conferences.count == 1, "expected one fixture conference from data")
        try expect(store.conferences.first?.id == "testconf-2026", "unexpected conference id from data")
    }

    private static func checkUnknownConferenceDataValuesUseFallbacks() throws {
        let json = """
        [
          {
            "id": "futureconf-2026",
            "name": "FutureConf",
            "fullName": "Future Conference",
            "year": 2026,
            "field": ["testing"],
            "subcategory": "future-category",
            "location": "Online",
            "websiteUrl": "https://example.com/futureconf",
            "sourceUrl": "https://example.com/futureconf/cfp",
            "sourceCheckedAt": "2026-06-12",
            "timezone": "AoE",
            "deadlines": [
              {
                "id": "full-paper",
                "label": "Full Paper Submission",
                "date": "2026-06-01",
                "time": "23:59",
                "timezone": "AoE",
                "type": "future-kind",
                "isPrimary": true
              }
            ]
          }
        ]
        """
        let store = try ConferenceStore.load(from: Data(json.utf8))
        let conference = try require(store.conferences.first)
        let deadline = try require(conference.primaryDeadline)

        try expect(conference.subcategory == .generalAI, "unknown subcategory should fallback to General AI")
        try expect(deadline.type == .submission, "unknown deadline type should fallback to submission")
    }

    private static func checkPreferredConferenceData() throws {
        let fileManager = FileManager.default
        let fixtureURL = try require(Bundle.module.url(forResource: "conferences-fixture", withExtension: "json"))
        let temporaryDirectory = fileManager.temporaryDirectory
            .appendingPathComponent("DdayCoreChecks-\(UUID().uuidString)", isDirectory: true)
        let cacheURL = temporaryDirectory.appendingPathComponent("conferences.json")

        try fileManager.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
        defer {
            try? fileManager.removeItem(at: temporaryDirectory)
        }

        let updater = ConferenceDataUpdater(
            remoteURL: URL(string: "https://example.invalid/conferences.json")!,
            cacheURL: cacheURL,
            fileManager: fileManager
        )
        let fixture = try JSONSerialization.jsonObject(with: Data(contentsOf: fixtureURL))
        let template = try require((fixture as? [[String: Any]])?.first)
        func catalog(_ source: String, dates: [String]) throws -> Data {
            try JSONSerialization.data(withJSONObject: dates.enumerated().map { index, date in
                template.merging(["id": "\(source)-\(index)", "sourceCheckedAt": date]) { _, new in new }
            })
        }
        let bundledURL = temporaryDirectory.appendingPathComponent("bundled.json")
        try catalog("bundle", dates: ["2026-01-01", "2026-06-12", "2026-02-01"]).write(to: bundledURL)
        try expect(updater.cachedDataModifiedAt() == nil, "The bundled catalog is not a successful download")
        let initial = try updater.loadPreferred(bundledURL: bundledURL)
        try expect(initial.conference(id: "bundle-1") != nil, "expected bundle without a cache")
        for (date, expected) in [("2026-06-11", "bundle"), ("2026-06-12", "cache"), ("2026-06-13", "cache")] {
            try catalog("cache", dates: ["2026-03-01", date, "2026-04-01"]).write(to: cacheURL)
            let lastWrite = try require(updater.cachedDataModifiedAt())
            let selected = try updater.loadPreferred(bundledURL: bundledURL)
            try expect(updater.cachedDataModifiedAt() == lastWrite, "Reading a catalog must not advance last update time")
            try expect(selected.conference(id: "\(expected)-1") != nil, "expected \(expected) for cache checked \(date)")
        }
        try Data("invalid bundle".utf8).write(to: bundledURL)
        let fallback = try updater.loadPreferred(bundledURL: bundledURL)
        try expect(fallback.conference(id: "cache-1") != nil, "valid cache must survive an invalid bundle")

        let cacheOnly = try updater.loadPreferred(bundledURL: nil)
        try expect(cacheOnly.conference(id: "cache-1") != nil, "missing bundle should still use cache")

        let payloads = [("not JSON", Data("not json".utf8))] + (try invalidConferencePayloads())
        for (label, payload) in payloads {
            try payload.write(to: cacheURL)
            let store = try updater.loadPreferred(bundledURL: fixtureURL)
            try expect(store.conferences.first?.id == "testconf-2026", "expected bundled data after \(label) cache")
            try expect(!fileManager.fileExists(atPath: cacheURL.path), "\(label) cache should be removed")
        }
    }

    private static func checkInvalidConferenceDataIsRejected() throws {
        for (label, payload) in try invalidConferencePayloads() {
            do {
                _ = try ConferenceStore.load(from: payload)
                throw CheckError("invalid catalog was accepted: \(label)")
            } catch is ConferenceDataValidationError {
            } catch is DeadlineCalculationError { }
        }
        let empty = try ConferenceStore.load(from: Data("[]".utf8))
        try expect(empty.conferences.isEmpty, "an empty catalog remains a supported state")
    }

    private static func invalidConferencePayloads() throws -> [(String, Data)] {
        let fixtureURL = try require(Bundle.module.url(forResource: "conferences-fixture", withExtension: "json"))
        let raw = try JSONSerialization.jsonObject(with: Data(contentsOf: fixtureURL))
        let conferences = try require(raw as? [[String: Any]])
        let conference = try require(conferences.first)
        let deadlines = try require(conference["deadlines"] as? [[String: Any]])
        let deadline = try require(deadlines.first)
        var catalogs: [(String, [[String: Any]])] = [
            ("duplicate conference ID", [conference, conference]),
            ("invalid source date", [conference.merging(["sourceCheckedAt": "2026-02-30"]) { _, new in new }]),
            ("empty conference ID", [conference.merging(["id": " "]) { _, new in new }]),
            ("invalid conference timezone", [conference.merging(["timezone": "Not/AZone"]) { _, new in new }]),
            ("empty deadlines", [conference.merging(["deadlines": []]) { _, new in new }]),
            ("duplicate deadline ID", [conference.merging(["deadlines": [deadline, deadline]]) { _, new in new }])
        ]
        for (key, value) in [("id", ""), ("date", "2026-extra-05-27"), ("date", "2026-02-29"),
                             ("time", "12:bad:30"), ("timezone", "Not/AZone")] {
            let invalidDeadline = deadline.merging([key: value]) { _, new in new }
            catalogs.append(("invalid deadline \(key): \(value)", [
                conference.merging(["deadlines": [invalidDeadline]]) { _, new in new }
            ]))
        }
        return try catalogs.map { label, catalog in
            (label, try JSONSerialization.data(withJSONObject: catalog))
        }
    }

    private static func checkLoadsProjectConferenceData() throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let url = root.appendingPathComponent("data/conferences.json")
        let store = try ConferenceStore.load(from: url)

        try expect(store.conferences.count >= 29, "expected at least 29 seed conferences")
        let acl = try require(store.conference(id: "acl-2027"))
        let mlsys = try require(store.conference(id: "mlsys-2027"))
        let icml = try require(store.conference(id: "icml-2027"))
        let naacl = try require(store.conference(id: "naacl-2027"))
        let papers = ConferenceQuery(filter: .papers)
        try expect(ConferenceQuery("  aCl 2027년 KYOTO NLP ARR  ", filter: .papers).deadlines(in: acl).map(\.id) == ["arr-submission"],
                   "Search across name, edition, venue, category and phase")
        try expect(ConferenceQuery("ARR", filter: .papers).deadlines(in: icml).isEmpty,
                   "A generic full paper is not an ARR submission")
        try expect(ConferenceQuery("ACL-2027", filter: .papers).deadlines(in: acl) == papers.deadlines(in: acl),
                   "Accept a hyphen between name and year")
        try expect(ConferenceQuery("2026").deadlines(in: acl).isEmpty, "Year selects the conference edition")
        try expect(!ConferenceQuery("international conference on machine learning").deadlines(in: icml).isEmpty,
                   "Search by full name")
        try expect(papers.deadlines(in: icml).map(\.type) == [.abstract, .submission], "Include abstracts and papers")
        try expect(papers.deadlines(in: mlsys).map(\.id) == ["full-paper"], "Exclude author response from submissions")
        try expect(ConferenceQuery("rebuttal", filter: .response).deadlines(in: mlsys).map(\.id) == ["author-response"],
                   "Recognize author responses independently of the wire type")
        try expect(ConferenceQuery("리뷰", filter: .reviews).deadlines(in: naacl).map(\.id) == ["meta-reviews-released"],
                   "Review publication is separate from decisions")
        try expect(ConferenceQuery(filter: .decision).deadlines(in: naacl).map(\.id) == ["notification"],
                   "Decisions exclude reviews")
        try expect(ConferenceQuery(filter: .commitment).deadlines(in: naacl).map(\.id) == ["commitment"],
                   "Commitment is a separate phase")
        for conference in store.conferences {
            try expect(ConferenceQuery("  ").deadlines(in: conference) == conference.deadlines, "Clearing search restores all deadlines")
            for deadline in conference.deadlines {
                let phases = DeadlineFilter.allCases.filter { $0 != .all && $0 != .papers && $0.includes(deadline) }
                try expect(phases.count == 1, "Each event needs exactly one detailed filter")
            }
        }
        try expect(
            store.conferences.allSatisfy { !$0.deadlines.isEmpty },
            "each conference must have at least one deadline"
        )
        try expect(
            store.conferences.contains { $0.id == "eccv-2026" && $0.subcategory == .cv },
            "expected ECCV 2026 in CV subcategory"
        )
        try expect(
            store.conferences.contains { $0.id == "emnlp-2026" && $0.subcategory == .nlp },
            "expected EMNLP 2026 in NLP subcategory"
        )
        try expect(
            store.conferences.contains { $0.id == "neurips-2026" && $0.subcategory == .ml },
            "expected NeurIPS 2026 in ML subcategory"
        )
        try expect(
            store.conferences.contains { $0.id == "kdd-2026" && $0.subcategory == .ml },
            "expected KDD 2026 in ML subcategory"
        )
        try expect(
            store.conferences.contains { $0.id == "accv-2026" && $0.subcategory == .cv },
            "expected ACCV 2026 in CV subcategory"
        )
        try expect(
            store.conferences.contains { $0.id == "colm-2026" && $0.subcategory == .nlp },
            "expected COLM 2026 in NLP subcategory"
        )
        try expect(
            store.conferences.contains { $0.id == "sigir-2026" && $0.subcategory == .nlp },
            "expected SIGIR 2026 in NLP subcategory"
        )
        try expect(
            store.conferences.contains { $0.id == "ijcai-ecai-2026" && $0.subcategory == .generalAI },
            "expected IJCAI-ECAI 2026 in General AI subcategory"
        )
        try expect(
            store.conferences.contains { $0.id == "kr-2026" && $0.subcategory == .generalAI },
            "expected KR 2026 in General AI subcategory"
        )

        try checkProjectConferenceDataUsesStableFeedSchema(url: url)
    }

    private static func checkBundledMacConferenceDataMatchesPublicData() throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let publicURL = root.appendingPathComponent("data/conferences.json")
        let bundledURL = root.appendingPathComponent("Sources/DdayApp/Resources/conferences.json")

        let publicData = try Data(contentsOf: publicURL)
        let bundledData = try Data(contentsOf: bundledURL)

        try expect(
            publicData == bundledData,
            "Sources/DdayApp/Resources/conferences.json must match data/conferences.json"
        )
    }

    private static func checkBundledAndroidConferenceDataMatchesPublicData() throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let publicURL = root.appendingPathComponent("data/conferences.json")
        let bundledURL = root.appendingPathComponent(
            "Apps/Android/app/src/main/assets/conferences.json"
        )

        let publicData = try Data(contentsOf: publicURL)
        let bundledData = try Data(contentsOf: bundledURL)

        try expect(
            publicData == bundledData,
            "Apps/Android/app/src/main/assets/conferences.json must match data/conferences.json"
        )
    }

    private static func checkProjectConferenceDataUsesStableFeedSchema(url: URL) throws {
        let data = try Data(contentsOf: url)
        let raw = try JSONSerialization.jsonObject(with: data)
        guard let conferences = raw as? [[String: Any]] else {
            throw CheckError("project conference data must be a JSON array of objects")
        }

        let allowedSubcategories = Set(ConferenceSubcategory.allCases.map(\.rawValue))
        let allowedDeadlineKinds: Set<String> = [
            "abstract",
            "submission",
            "supplementary",
            "notification",
            "camera-ready",
            "conference-start",
            "conference-end"
        ]
        var conferenceIDs = Set<String>()

        for conference in conferences {
            let id = try require(conference["id"] as? String)
            try expect(conferenceIDs.insert(id).inserted, "duplicate conference id: \(id)")

            let subcategory = try require(conference["subcategory"] as? String)
            try expect(
                allowedSubcategories.contains(subcategory),
                "unknown conference subcategory in published feed: \(subcategory)"
            )

            try expectWebURL(conference["websiteUrl"] as? String, field: "\(id).websiteUrl")
            try expectWebURL(conference["sourceUrl"] as? String, field: "\(id).sourceUrl")
            try expectValidDate(conference["sourceCheckedAt"] as? String, field: "\(id).sourceCheckedAt")
            try expectValidTimeZone(conference["timezone"] as? String, field: "\(id).timezone")

            guard let deadlines = conference["deadlines"] as? [[String: Any]], !deadlines.isEmpty else {
                throw CheckError("conference \(id) must have at least one deadline")
            }

            var deadlineIDs = Set<String>()
            for deadline in deadlines {
                let deadlineID = try require(deadline["id"] as? String)
                try expect(deadlineIDs.insert(deadlineID).inserted, "duplicate deadline id: \(id).\(deadlineID)")

                let kind = try require(deadline["type"] as? String)
                try expect(allowedDeadlineKinds.contains(kind), "unknown deadline type in published feed: \(kind)")
                try expectValidDate(deadline["date"] as? String, field: "\(id).\(deadlineID).date")

                if let time = deadline["time"] as? String {
                    try expectValidTime(time, field: "\(id).\(deadlineID).time")
                }
                try expectValidTimeZone(
                    deadline["timezone"] as? String,
                    field: "\(id).\(deadlineID).timezone"
                )
            }
        }
    }

    private static func expectWebURL(_ value: String?, field: String) throws {
        let urlString = try require(value)
        let url = try require(URL(string: urlString))

        try expect(url.scheme?.lowercased() == "https", "\(field) must be https")
    }

    private static func expectValidDate(_ value: String?, field: String) throws {
        let date = try require(value)
        let parts = date.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else {
            throw CheckError("\(field) must use yyyy-mm-dd")
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!

        var components = DateComponents()
        components.calendar = calendar
        components.timeZone = calendar.timeZone
        components.year = parts[0]
        components.month = parts[1]
        components.day = parts[2]

        try expect(components.isValidDate(in: calendar), "\(field) must be a valid date")
    }

    private static func expectValidTime(_ value: String, field: String) throws {
        let parts = value.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else {
            throw CheckError("\(field) must use HH:mm")
        }

        try expect((0...23).contains(parts[0]) && (0...59).contains(parts[1]), "\(field) must be a valid time")
    }

    private static func expectValidTimeZone(_ value: String?, field: String) throws {
        let identifier = try require(value)
        do {
            _ = try DeadlineCalculator().resolvedTimeZone(identifier)
        } catch {
            throw CheckError("\(field) must be AoE or a valid IANA timezone identifier")
        }
    }

    private static func expect(
        _ condition: @autoclosure () -> Bool,
        _ message: String
    ) throws {
        if !condition() {
            throw CheckError(message)
        }
    }

    private static func require<T>(_ value: T?) throws -> T {
        guard let value else {
            throw CheckError("required value was nil")
        }

        return value
    }

    private static func utcCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }
}

private struct CheckError: Error, CustomStringConvertible {
    let description: String

    init(_ description: String) {
        self.description = description
    }
}

try DdayCoreChecks.run()
