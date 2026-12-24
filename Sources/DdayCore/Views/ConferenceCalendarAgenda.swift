#if os(iOS) || os(macOS)
import SwiftUI

struct ConferenceCalendarAgenda: View {
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let selected: Date
    let events: [ConferenceCalendarEvent]
    let noSeries: Bool
    let filtered: Bool
    let korean: Bool
    let dateStyle: Date.FormatStyle
    let showAll: () -> Void
    let onOpenDeadline: ((Conference, ConferenceDeadline) -> Void)?

    private var title: String {
        selected.formatted(dateStyle.weekday(.wide).month(.wide).day())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            entries
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder var pane: some View {
#if os(iOS)
        if #available(iOS 27.3, *) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) { entries }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { shareButton }
                }
            }
            .toolbarContainerBehavior(.local)
        } else {
            ScrollView { self.padding() }
        }
#else
        ScrollView { self.padding() }
#endif
    }

    private var header: some View {
        HStack {
            Text(verbatim: title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            shareButton
        }
    }

    @ViewBuilder private var shareButton: some View {
        if !events.isEmpty {
            ShareLink(item: events.map(summary).joined(separator: "\n\n")) {
                Label(korean ? "이날 일정 공유" : "Share day’s events", systemImage: "square.and.arrow.up")
            }
            .labelStyle(.iconOnly)
            .accessibilityIdentifier("calendar.agenda.share")
        }
    }

    private var entries: some View {
        VStack(alignment: .leading, spacing: 16) {
            agendaContents
        }
        .id(selected)
        .transition(.opacity)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: selected)
    }

    @ViewBuilder private var agendaContents: some View {
        if noSeries {
            Text(korean ? "표시할 학회를 선택해 주세요." : "Select conferences to show on the calendar.")
                .foregroundStyle(.secondary)
        } else if events.isEmpty {
            Text(korean ? "이 날짜에 학회 일정이 없습니다." : "No conference events on this date.")
                .foregroundStyle(.secondary)
        } else {
            ForEach(events) { event in
                if event.id != events.first?.id { Divider() }
                row(event)
            }
        }
        if events.isEmpty && filtered {
            Button(korean ? "전체 학회 보기" : "Show all conferences", action: showAll)
                .buttonStyle(.bordered)
        }
    }

    private func row(_ event: ConferenceCalendarEvent) -> some View {
        let title = "\(event.conference.name) \(event.conference.year)"
        let label = agendaLabel(event)
        return VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: title)
                    .font(.body.weight(.semibold))
                Text(verbatim: label)
                Text(verbatim: timeLabel(event))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if let time = event.deadline.time {
                    let source = "\(event.deadline.date) \(time) \(event.deadline.timezone)"
                    Text(verbatim: korean ? "원문 시각 · \(source)" : "As published · \(source)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
            .draggable(summary(event))
            .contextMenu {
                if let onOpenDeadline {
                    Button {
                        onOpenDeadline(event.conference, event.deadline)
                    } label: {
                        Label(korean ? "상세 보기" : "Details", systemImage: "info.circle")
                    }
                }
                ShareLink(item: summary(event)) {
                    Label(korean ? "이 일정 공유" : "Share event", systemImage: "square.and.arrow.up")
                }
                if let source = sourceURL(event.conference) {
                    Link(destination: source) {
                        Label(korean ? "원문" : "Source", systemImage: "arrow.up.right.square")
                    }
                }
            }
            let layout = size.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 16))
            layout {
                if let onOpenDeadline {
                    Button {
                        onOpenDeadline(event.conference, event.deadline)
                    } label: {
                        Label(korean ? "상세 보기" : "Details", systemImage: "info.circle")
                            .frame(minHeight: 44)
                    }
                    .accessibilityHint("\(title) · \(label)")
                    .accessibilityIdentifier("calendar.agenda.open.\(event.conference.id).\(event.deadline.id)")
                }
                if let source = sourceURL(event.conference) {
                    Link(destination: source) {
                        Label(korean ? "원문" : "Source", systemImage: "arrow.up.right.square")
                            .frame(minHeight: 44)
                    }
                    .accessibilityHint(title)
                }
            }
            .buttonStyle(.borderless)
        }
    }

    private func sourceURL(_ conference: Conference) -> URL? {
        if conference.sourceUrl.isWebURL { return conference.sourceUrl }
        return conference.websiteUrl.isWebURL ? conference.websiteUrl : nil
    }

    private func agendaLabel(_ event: ConferenceCalendarEvent) -> String {
        if event.isOngoing {
            let phase = ConferenceShortcutEntry(conference: event.conference, deadline: event.deadline).phase(korean: korean)
            let name = phase.replacingOccurrences(of: " 시작", with: "").replacingOccurrences(of: " Start", with: "", options: .caseInsensitive)
            return korean ? "\(name) · 진행 중" : "\(name) · In progress"
        }
        return ConferenceShortcutEntry(conference: event.conference, deadline: event.deadline).phase(korean: korean)
    }

    private func timeLabel(_ event: ConferenceCalendarEvent) -> String {
        if event.isAllDay { return korean ? "종일" : "All day" }
        if event.deadline.time == nil {
            let source = "\(event.deadline.date) · \(event.deadline.timezone)"
            return korean ? "\(source) · 시각 미공개" : "\(source) · Time unspecified"
        }
        return event.date.formatted(dateStyle.hour().minute().timeZone(.specificName(.short)))
    }

    private func summary(_ event: ConferenceCalendarEvent) -> String {
        if event.isAllDay {
            // The selected day of an ongoing conference can differ from its start date.
            let day = event.date.formatted(dateStyle.year().month(.wide).day())
            return [
                "\(event.conference.name) \(event.conference.year) · \(agendaLabel(event))",
                "\(day) · \(timeLabel(event))",
                sourceURL(event.conference)?.absoluteString
            ].compactMap { $0 }.joined(separator: "\n")
        }
        return ConferenceShortcutEntry(conference: event.conference, deadline: event.deadline)
            .text(timeZone: dateStyle.timeZone, includeDayCount: false, korean: korean)
    }
}
#endif
