import DdayCore
import SwiftUI

struct HomeScreen: View {
    @State private var searchText = ""
    @EnvironmentObject private var model: MobileAppModel
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 60)) { _ in
                GeometryReader { geometry in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 24) {
                            let main = model.featuredSummary
                            let second = model.secondarySummary
                            let wide = geometry.size.width >= 760 && size < .xxLarge && main != nil && second != nil
                            let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 20))
                                              : AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
                            if searchText.isEmpty || model.errorMessage != nil {
                                layout { featured(main, second) }
                                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: [main?.id, second?.id])
                            }
                            if model.errorMessage == nil {
                                CalendarExport { add in
                                    UpcomingDeadlinesSection(searchText: searchText) { summary in
                                        add(model.calendarEventDrafts(for: summary))
                                    }
                                }
                            }
                        }
                        .padding()
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { DeadlineChangeBanner() }
            .navigationTitle(model.text.homeTitle)
            .searchable(text: $searchText, prompt: model.text.korean ? "학회명, 개최지, 연도, 분야" : "Conference, location, year, field")
        }
    }

    @ViewBuilder private func featured(_ main: MobileDeadlineSummary?, _ second: MobileDeadlineSummary?) -> some View {
        if let summary = main {
            DeadlineHero(summary: summary)
        } else if let errorMessage = model.errorMessage {
            ContentUnavailableView(
                model.text.conferenceDataUnavailable,
                systemImage: "exclamationmark.triangle",
                description: Text(errorMessage)
            )
        } else {
            ContentUnavailableView(
                model.text.noMainDday,
                systemImage: "pin",
                description: Text(model.text.noMainDdayDescription)
            )
        }

        if let summary = second {
            DeadlineHero(summary: summary, isSecondary: true)
        } else if model.secondarySource != nil {
            VStack(alignment: .leading, spacing: 8) {
                Text(model.text.secondaryDeadline).font(.headline)
                Text(model.text.conferenceDataUnavailable).foregroundStyle(.secondary)
                Button(model.text.removeSecondaryDday) {
                    model.clearSecondarySelection()
                }
            }
        } else if main != nil {
            Text(model.text.secondaryDeadlineHint)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

struct CalendarExport<Content: View>: View {
    @EnvironmentObject private var model: MobileAppModel
    @StateObject private var calendarWriter = MobileCalendarEventWriter()
    @State private var calendarAlert: CalendarAddAlert?
    @State private var venueChoices: [MobileCalendarEventDraft] = []
    let content: (@escaping ([MobileCalendarEventDraft]) -> Void) -> Content

    var body: some View {
        content(addToCalendar)
            .sensoryFeedback(trigger: calendarAlert?.id) { _, id in
                guard id != nil, let calendarAlert else { return nil }
                return calendarAlert.saved ? .success : .error
            }
            .confirmationDialog(
                model.text.chooseVenue,
                isPresented: Binding(
                    get: { !venueChoices.isEmpty },
                    set: { if !$0 { venueChoices = [] } }
                ),
                titleVisibility: .visible
            ) {
                ForEach(Array(venueChoices.enumerated()), id: \.offset) { _, draft in
                    Button(draft.title) { saveToCalendar(draft) }
                }
                Button(model.text.cancel, role: .cancel) {}
            }
            .alert(item: $calendarAlert) { alert in
                Alert(
                    title: Text(alert.title),
                    message: Text(alert.message),
                    dismissButton: .default(Text(model.text.ok))
                )
            }
    }

    private func addToCalendar(_ drafts: [MobileCalendarEventDraft]) {
        guard let draft = drafts.first else {
            calendarAlert = CalendarAddAlert(
                title: model.text.calendarEventAddFailed,
                message: model.text.conferenceDataUnavailable
            )
            return
        }

        if drafts.count > 1 {
            venueChoices = drafts
        } else {
            saveToCalendar(draft)
        }
    }

    private func saveToCalendar(_ draft: MobileCalendarEventDraft) {
        Task { @MainActor in
            do {
                try await calendarWriter.add(draft)
                calendarAlert = CalendarAddAlert(
                    title: model.text.calendarEventAdded,
                    message: draft.title,
                    saved: true
                )
            } catch MobileCalendarEventWriterError.accessDenied {
                calendarAlert = CalendarAddAlert(
                    title: model.text.calendarEventAddFailed,
                    message: model.text.calendarAccessDenied
                )
            } catch {
                calendarAlert = CalendarAddAlert(
                    title: model.text.calendarEventAddFailed,
                    message: error.localizedDescription
                )
            }
        }
    }
}

private struct CalendarAddAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    var saved = false
}

private struct DeadlineHero: View {
    @EnvironmentObject private var model: MobileAppModel
    let summary: MobileDeadlineSummary
    var isSecondary = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(isSecondary ? model.text.secondaryDeadline : model.text.mainDeadline)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(.secondary)
                if isSecondary {
                    Spacer()
                    Button {
                        model.clearSecondarySelection()
                    } label: {
                        Image(systemName: "minus.circle")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel(model.text.removeSecondaryDday)
                }
            }
            .frame(minHeight: 44, alignment: .leading)

            Text(summary.title)
                .font(.title)
                .fontWeight(.bold)

            DeadlineBadgeView(text: summary.display.text)

            VStack(alignment: .leading, spacing: 6) {
                Text(summary.deadlineLabel)
                    .font(.headline)
                if let status = summary.timeStatus {
                    ViewThatFits(in: .horizontal) {
                        Text(summary.localDateText).fixedSize()
                        VStack(alignment: .leading, spacing: 4) {
                            Text(summary.sourceDateText).lineLimit(1).minimumScaleFactor(0.6)
                            Text(status)
                        }
                    }
                    .foregroundStyle(.secondary)
                } else {
                    Text(summary.localDateText).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct UpcomingDeadlinesSection: View {
    @EnvironmentObject private var model: MobileAppModel
    @State private var collapsedGroupIDs: Set<String> = []
    @AppStorage("browseDeadlineFilter") private var filter: DeadlineFilter = .all
    let searchText: String
    let onAddToCalendar: (MobileDeadlineSummary) -> Void

    var body: some View {
        let groups = deadlineGroups
        ViewThatFits(in: .horizontal) {
            HStack { header }
            VStack(alignment: .leading) { header }
        }
        .onChange(of: searchText) { collapsedGroupIDs.removeAll() }
        .onChange(of: filter) { collapsedGroupIDs.removeAll() }
        if groups.isEmpty {
            ContentUnavailableView(
                model.text.noUpcomingDeadlines,
                systemImage: "calendar.badge.exclamationmark"
            )
        } else {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(groups) { group in
                    UpcomingDeadlineGroup(
                        id: group.id,
                        title: group.title,
                        summaries: group.summaries,
                        collapsedGroupIDs: $collapsedGroupIDs,
                        onAddToCalendar: onAddToCalendar
                    )
                }
            }
        }
    }

    @ViewBuilder private var header: some View {
        Text(model.text.upcoming).font(.headline).fixedSize()
        Spacer(minLength: 0)
        DeadlineFilterMenu(selection: $filter, korean: model.text.korean).fixedSize()
    }

    private var deadlineGroups: [UpcomingDeadlineGroupData] {
        let query = ConferenceQuery(searchText, filter: filter)
        var groups: [UpcomingDeadlineGroupData] = []
        let customSummaries = model.customDeadlineSummaries
            .filter { $0.display.remainingSeconds > 0 }
        if filter == .all && !query.hasText && !customSummaries.isEmpty {
            groups.append(
                UpcomingDeadlineGroupData(
                    id: "custom",
                    title: model.text.customTitle,
                    summaries: customSummaries
                )
            )
        }

        for subcategory in model.categories(for: query) {
            let summaries = model.upcomingSummaries(in: subcategory, matching: query)
            if !summaries.isEmpty {
                groups.append(
                    UpcomingDeadlineGroupData(
                        id: subcategory.rawValue,
                        title: model.text.subcategoryTitle(subcategory),
                        summaries: summaries
                    )
                )
            }
        }

        return groups
    }
}

private struct UpcomingDeadlineGroupData: Identifiable {
    let id: String
    let title: String
    let summaries: [MobileDeadlineSummary]
}

private struct UpcomingDeadlineGroup: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let id: String
    let title: String
    let summaries: [MobileDeadlineSummary]
    @Binding var collapsedGroupIDs: Set<String>
    let onAddToCalendar: (MobileDeadlineSummary) -> Void

    private var isExpanded: Bool {
        !collapsedGroupIDs.contains(id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(reduceMotion ? nil : .snappy) {
                    if isExpanded {
                        collapsedGroupIDs.insert(id)
                    } else {
                        collapsedGroupIDs.remove(id)
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.subheadline)
                        .fontWeight(.semibold)

                    Text("\(summaries.count)")
                        .font(.caption2.monospacedDigit())
                        .fontWeight(.semibold)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color(.tertiarySystemFill))
                        .clipShape(Capsule())

                    Spacer()

                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isExpanded ? 0 : -90))
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)

            if isExpanded {
                ForEach(summaries) { summary in
                    UpcomingDeadlineRow(
                        summary: summary,
                        onAddToCalendar: onAddToCalendar
                    )
                }
            }
        }
    }
}

private struct UpcomingDeadlineRow: View {
    @EnvironmentObject private var model: MobileAppModel
    let summary: MobileDeadlineSummary
    let onAddToCalendar: (MobileDeadlineSummary) -> Void

    @State private var presented: LiveDeadlineKey?
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 4))
        layout {
            Button {
                model.select(summary.source)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    if model.isSelected(summary.source) || model.isSecondarySelected(summary.source) {
                        let main = model.isSelected(summary.source)
                        Label(main ? model.text.mainDeadline : model.text.secondaryDeadline,
                              systemImage: main ? "pin.fill" : "2.circle.fill")
                            .font(.caption.bold())
                            .foregroundStyle(.tint)
                    }
                    DeadlineRowLabel(title: summary.title, subtitle: summary.deadlineLabel, countdown: summary.display.text)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("upcoming.select.\(summary.id)")
            .accessibilityHint(model.isSelected(summary.source) ? "" : model.text.setMainDday)
            .accessibilityAddTraits(model.isSelected(summary.source) ? .isSelected : [])
            .contextMenu { actions }

            HStack(spacing: size.isAccessibilitySize ? 20 : 4) {
                Button {
                    onAddToCalendar(summary)
                } label: {
                    Image(systemName: "calendar.badge.plus")
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(model.text.addToCalendar)
                Menu {
                    actions
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(model.text.korean ? "\(summary.title) 더 보기" : "More for \(summary.title)")
                .accessibilityIdentifier("upcoming.menu.\(summary.id)")
            }
            .font(.title3)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        }
        .padding()
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
        .sheet(item: $presented) { key in
            if let store = model.store {
                DeadlineDetailSheet(store: store, key: key, korean: model.text.korean)
            }
        }
    }

    @ViewBuilder private var actions: some View {
        if !model.isSelected(summary.source) {
            Button(model.text.setMainDday, systemImage: "pin") { model.select(summary.source) }
            if model.isSecondarySelected(summary.source) {
                Button(model.text.removeSecondaryDday, systemImage: "minus.circle") { model.clearSecondarySelection() }
            } else {
                Button(model.text.setSecondaryDday, systemImage: "2.circle") { model.selectSecondary(summary.source) }
            }
        }
        if case .conference(let id, let phase) = summary.source {
            Button(model.text.korean ? "상세 보기" : "Details", systemImage: "info.circle") {
                presented = LiveDeadlineKey(id, phase)
            }
        }
        Button(model.text.addToCalendar, systemImage: "calendar.badge.plus") { onAddToCalendar(summary) }
        if let url = summary.websiteURL, url.isWebURL {
            Link(destination: url) { Label(model.text.openConferenceWebsite, systemImage: "safari") }
        }
    }
}

struct DeadlineRowLabel: View {
    @Environment(\.dynamicTypeSize) private var size
    let title: String
    let subtitle: String?
    let countdown: String?

    var body: some View {
        let vertical = size >= .xxLarge
        let layout = vertical ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout())
        layout {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).fontWeight(.semibold)
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let countdown {
                Text(countdown)
                    .font(.headline.monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .layoutPriority(1)
            }
        }
        .multilineTextAlignment(.leading)
    }
}

struct DeadlineChangeBanner: View {
    @EnvironmentObject private var model: MobileAppModel
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        if let change = model.lastChange {
            let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
            layout {
                Text(change.message)
                    .font(.subheadline)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack {
                    Button(model.text.korean ? "실행 취소" : "Undo") { model.undoLastChange() }
                        .accessibilityIdentifier("deadline.undo")
                    Button { model.dismissChange(change.id) } label: {
                        Image(systemName: "xmark").frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel(model.text.korean ? "닫기" : "Dismiss")
                }
                .fixedSize()
            }
            .padding(.horizontal)
            .background(.regularMaterial)
            .task(id: change.id) {
                if voiceOver {
                    AccessibilityNotification.Announcement(change.message).post()
                    return
                }
                do { try await Task.sleep(for: .seconds(10)) } catch { return }
                model.dismissChange(change.id)
            }
        }
    }
}

#Preview {
    HomeScreen()
        .environmentObject(MobileAppModel())
}
