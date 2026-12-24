import Foundation

private struct DualWidgetCheckFailure: Error, CustomStringConvertible {
    let description: String
}

@main
private enum DualWidgetChecks {
    static func main() throws {
        try checkIndependentStorage()
        try checkMergedTransitions()
        try checkCappedTimelineResumes()
        try checkSingleAndEmptyTimelines()
        try checkDateOnlyTimeline()
        try checkPaletteContrast()
        try checkExpandedWidgetSelection()
        try checkSevenMidnights()
        print("PASS: 8 dual widget checks (legacy storage, independent removal, merged countdowns, bounded timeline continuation, date-only deadlines, contrast, preview selection)")
    }

    private static func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        guard condition() else { throw DualWidgetCheckFailure(description: message) }
    }

    private static let now = ISO8601DateFormatter().date(from: "2026-11-11T09:00:00Z")!
    private static var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 0)!
        return value
    }

    private static func snapshot(_ title: String, minutes: Double) -> MobileWidgetDeadlineSnapshot {
        MobileWidgetDeadlineSnapshot(
            title: title, deadlineText: "D-Day", deadlineLabel: "Full Paper",
            localDateText: "Today", sourceDateText: "Test deadline",
            deadlineDate: now.addingTimeInterval(minutes * 60), updatedAt: now
        )
    }

    private static func checkExpandedWidgetSelection() throws {
        let main = snapshot("ACL", minutes: 15)
        let second = snapshot("ICML", minutes: 30)
        let both = ExpandedWidgetSelection(main: main, secondary: second)
        try expect(both.first == main && both.second == second && both.firstSlot == .main,
                   "The preview and medium widget must show the same two deadlines in order")
        let single = ExpandedWidgetSelection(main: main, secondary: nil)
        try expect(single.first == main && single.second == nil && single.firstSlot == .main,
                   "A main-only selection must use the single-deadline layout")
        let secondOnly = ExpandedWidgetSelection(main: nil, secondary: second)
        try expect(secondOnly.first == second && secondOnly.second == nil && secondOnly.firstSlot == .secondary,
                   "A secondary-only selection must appear once, retaining its original slot")
        let empty = ExpandedWidgetSelection(main: nil, secondary: nil)
        try expect(empty.first == nil && empty.second == nil,
                   "The settings example must not become the actual widget selection")
    }

    private static func checkDateOnlyTimeline() throws {
        var seoul = calendar
        seoul.timeZone = TimeZone(identifier: "Asia/Seoul")!
        var event = MobileWidgetDeadlineSnapshot(
            title: "ACL", deadlineText: "D-1", deadlineLabel: "Notification",
            localDateText: "Nov 12 at 8:59 PM", sourceDateText: "2026-11-11 AoE",
            deadlineDate: ISO8601DateFormatter().date(from: "2026-11-12T11:59:00Z")!, updatedAt: now
        )
        for precision: Bool? in [nil, false] {
            event.hasExactTime = precision
            let today = event.refreshed(now: now, calendar: seoul)
            try expect(today.deadlineText == "D-Day" && today.localDateText == "2026-11-11 AoE",
                       "Legacy and current date-only snapshots must never invent a time or shift a day")
            try expect(event.refreshed(now: now.addingTimeInterval(6 * 3600), calendar: seoul).deadlineText == "D+1",
                       "Date-only snapshots must advance at local midnight")
            let dates = MobileWidgetTimelinePlanner.entryDates(now: now, snapshot: event, calendar: seoul)
            try expect(dates.count == 8 && dates.dropFirst().allSatisfy { $0 == seoul.startOfDay(for: $0) },
                       "Date-only events need local midnights, never fabricated countdowns")
        }
        var paper = event
        let cutoff = ISO8601DateFormatter().date(from: "2026-11-12T12:00:00Z")!
        paper.sourceDayEnd = cutoff
        let stored = try JSONDecoder().decode(MobileWidgetDeadlineSnapshot.self, from: JSONEncoder().encode(paper))
        let before = stored.refreshed(now: cutoff.addingTimeInterval(-1), calendar: seoul)
        try expect(before.deadlineText == "D-Day" && before.sourceDayEnd == cutoff, "A late AoE paper remains due")
        try expect(before.refreshed(now: cutoff, calendar: seoul).deadlineText == "D+1", "Advance at the exact cutoff")
        try expect(MobileWidgetTimelinePlanner.timeline(now: now, snapshots: [stored], calendar: seoul).dates.contains(cutoff),
                   "The snapshot needs its AoE cutoff in the timeline")
        var noTime = snapshot("ICML", minutes: 25)
        noTime.hasExactTime = false
        try expect(noTime.refreshed(now: now, calendar: calendar).deadlineText == "D-Day",
                   "An explicitly untimed event must never count down even with an unknown source format")
        let exact = MobileWidgetDeadlineSnapshot(
            title: "ACL", deadlineText: "D-Day", deadlineLabel: "Paper",
            localDateText: "Nov 11 at 8:59 PM", sourceDateText: "2026-11-10 23:59 AoE",
            deadlineDate: ISO8601DateFormatter().date(from: "2026-11-11T11:59:00Z")!, updatedAt: now
        )
        try expect(exact.refreshed(now: now, calendar: seoul).deadlineText == "H-3",
                   "An older snapshot with an explicit 23:59 clock must keep its countdown")
        let combined = MobileWidgetTimelinePlanner.timeline(now: now, snapshots: [event, exact], calendar: seoul)
        try expect(combined.dates == MobileWidgetTimelinePlanner.entryDates(now: now, snapshot: exact, calendar: seoul),
                   "The selected exact event must keep its timeline alongside a date-only event")
    }

    private static func checkPaletteContrast() throws {
        let gray = MobileWidgetRGBColor(red: 118, green: 118, blue: 118)
        try expect(MobileWidgetRGBColor.black.contrast(with: .white) == 21 &&
                   gray.contrast(with: .white) > 4.5 && gray.contrast(with: gray) == 1,
                   "Relative luminance must use linear sRGB")
        for dark in [true, false] {
            for background in MobileWidgetBackground.allCases {
                for text in MobileWidgetTextColor.allCases {
                    for color in [gray, .white, .black, .navy, .defaultGlassTint, .defaultText] {
                        let appearance = MobileWidgetAppearance(
                            background: background, textColor: text, backgroundRGB: color, textRGB: color
                        )
                        let palette = MobileWidgetPalette(appearance: appearance, darkMode: dark)
                        try expect(palette.primary.contrast(with: palette.background) >= 4.5 &&
                                   palette.secondary.contrast(with: palette.background) >= 4.5,
                                   "Every full-color text style must remain readable")
                        if text == .custom {
                            let unsafe = color.contrast(with: palette.background) < 4.5
                            try expect(palette.usesFallback == unsafe &&
                                       palette.primary == (unsafe ? palette.background.contrastingText : color),
                                       "Replace only unsafe custom colors and report the adjustment")
                        }
                        if text == .automatic {
                            try expect(!palette.usesFallback, "Automatic contrast needs no correction notice")
                        }
                    }
                }
            }
        }
    }

    private static func checkIndependentStorage() throws {
        let suite = "dev.mindw.Dday.dual-widget-checks.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let main = snapshot("ACL", minutes: 30)
        let secondary = snapshot("ICML", minutes: 90)
        // Seed exactly the key and JSON shape used before the second deadline existed.
        defaults.set(try JSONEncoder().encode(main), forKey: "selectedDeadlineSnapshot")
        let store = MobileWidgetSnapshotStore(defaults: defaults)
        try expect(store.load() == main && store.loadSecondary() == nil, "Legacy main must load unchanged")
        store.saveSecondary(secondary)
        try expect(store.load() == main && store.loadSecondary() == secondary, "Adding second must preserve main")
        store.clearSecondary()
        try expect(store.load() == main && store.loadSecondary() == nil, "Removing second must preserve main")
        store.saveSecondary(secondary)
        store.clear()
        try expect(store.load() == nil && store.loadSecondary() == secondary, "Removing main must preserve second")
        store.save(main)
        defaults.set(Data("broken".utf8), forKey: "secondaryDeadlineSnapshot")
        try expect(store.load() == main && store.loadSecondary() == nil, "Corrupt second must not invalidate main")
    }

    private static func checkSevenMidnights() throws {
        var west = calendar
        west.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        for start in ["2027-03-13T12:00:00Z", "2027-11-06T12:00:00Z"] {
            let today = ISO8601DateFormatter().date(from: start)!
            let far = snapshot("ACL", minutes: 600 * 1440)
            let dates = MobileWidgetTimelinePlanner.entryDates(now: today, snapshot: far, calendar: west)
            let expected = (1...7).compactMap { west.date(byAdding: .day, value: $0, to: west.startOfDay(for: today)) }
            try expect(dates == [today] + expected, "Seven local midnights across DST")
        }
    }

    private static func checkMergedTransitions() throws {
        let main = snapshot("ACL", minutes: 5)
        let secondary = snapshot("ICML", minutes: 8.5)
        let dates = MobileWidgetTimelinePlanner.timeline(now: now, snapshots: [main, secondary], calendar: calendar).dates
        let expected = Set([main, secondary].flatMap {
            MobileWidgetTimelinePlanner.entryDates(now: now, snapshot: $0, calendar: calendar)
        }).sorted()
        try expect(dates == expected, "Both countdown transition sets must be represented in order")
        try expect(dates.contains(main.deadlineDate) && dates.contains(secondary.deadlineDate), "Both exact deadlines must be represented")
        try expect(secondary.refreshed(now: now.addingTimeInterval(30), calendar: calendar).deadlineText == "M-8", "Second countdown must update at its own minute boundary")
        try expect(main.refreshed(now: main.deadlineDate, calendar: calendar).deadlineText == "D-Day", "Main must stop counting down at its deadline")
    }

    private static func checkCappedTimelineResumes() throws {
        let snapshots = [snapshot("ACL", minutes: 120), snapshot("ICML", minutes: 120.5)]
        let allDates = Set(snapshots.flatMap {
            MobileWidgetTimelinePlanner.entryDates(now: now, snapshot: $0, calendar: calendar)
        }).sorted()
        let plan = MobileWidgetTimelinePlanner.timeline(now: now, snapshots: snapshots, calendar: calendar)
        let dates = plan.dates
        try expect(allDates.count > 90 && dates.count == 90, "Two offset countdowns must respect the 90-entry budget")
        try expect(snapshots.allSatisfy { dates.contains($0.deadlineDate) }, "Both exact deadlines must survive capping even if reload is delayed")
        for value in snapshots {
            try expect((1...30).allSatisfy { dates.contains(value.deadlineDate.addingTimeInterval(Double(-60 * $0))) },
                       "The final half hour of each countdown takes priority")
        }
        let continuous = allDates.prefix { dates.contains($0) }
        try expect(plan.nextRefresh > now && plan.nextRefresh == continuous.last, "Reload must occur at the continuous horizon, before skipped transitions")
        try expect(plan.nextRefresh < snapshots[0].deadlineDate, "Reload must not wait for appended deadline entries")
        try expect(dates == dates.sorted() && Set(dates).count == dates.count, "Reserved deadline entries must remain unique and ordered")
        let continued = MobileWidgetTimelinePlanner.timeline(now: plan.nextRefresh, snapshots: snapshots, calendar: calendar).dates
        try expect(snapshots.allSatisfy { continued.contains($0.deadlineDate) }, "Continuation must include both remaining deadlines")
        try expect(continued.first == plan.nextRefresh, "Continuation must start at its requested refresh time")
    }

    private static func checkSingleAndEmptyTimelines() throws {
        let main = snapshot("ACL", minutes: 45)
        let legacy = MobileWidgetTimelinePlanner.entryDates(now: now, snapshot: main, calendar: calendar)
        try expect(MobileWidgetTimelinePlanner.timeline(now: now, snapshots: [main], calendar: calendar).dates == legacy, "One deadline must retain its existing timeline")
        try expect(MobileWidgetTimelinePlanner.timeline(now: now, snapshots: [], calendar: calendar).dates == [now], "Empty timeline needs an initial entry")
        let dates = MobileWidgetTimelinePlanner.timeline(now: now, snapshots: [.emptySecondary], calendar: calendar).dates
        try expect(dates == [now], "Missing second selection must not schedule a false countdown")
        try expect(DeadlineWidgetConfigurationIntent().selection == .main, "Existing widget configurations must default to main")
    }
}
