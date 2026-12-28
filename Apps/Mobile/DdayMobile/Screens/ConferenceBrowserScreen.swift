import DdayCore
import SwiftUI

struct ConferenceBrowserScreen: View {
    @EnvironmentObject private var model: MobileAppModel

    @State private var searchText = ""
    @AppStorage("browseDeadlineFilter") private var filter: DeadlineFilter = .all

    private struct Result: Identifiable {
        let conference: Conference
        let summary: MobileDeadlineSummary
        var id: String { conference.id }
    }

    private func results(for query: ConferenceQuery) -> [Result] {
        let categories = model.categories(for: query)
        return (model.store?.conferences ?? []).compactMap { conference in
            guard categories.contains(conference.subcategory) else { return nil }
            let events = model.summaries(for: conference, matching: query)
            guard let next = events.first(where: { $0.display.remainingSeconds > 0 }) ?? events.last else { return nil }
            return Result(conference: conference, summary: next)
        }
    }

    var body: some View {
        let query = ConferenceQuery(searchText, filter: filter)
        let matches = results(for: query)
        NavigationSplitView {
            List {
                Section {
                    DeadlineFilterMenu(selection: $filter, korean: model.text.korean)
                } footer: {
                    if query.hasText {
                        Text(model.text.korean ? "모든 분야에서 검색합니다." : "Searching all fields.")
                    }
                }
                ForEach(model.categories(for: query), id: \.rawValue) { category in
                    let items = matches.filter { $0.conference.subcategory == category }
                    let title = model.text.subcategoryTitle(category)
                    rows(items.filter { $0.summary.display.remainingSeconds > 0 }, title: title, query: query)
                    rows(items.filter { $0.summary.display.remainingSeconds <= 0 },
                         title: "\(title) · \(model.text.pastConferences)", query: query)
                }
                if matches.isEmpty {
                    ContentUnavailableView(model.text.noConferences, systemImage: "magnifyingglass")
                }
            }
            .navigationTitle(model.text.conferencesTab)
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: model.text.korean ? "학회명, 개최지, 연도, 분야" : "Conference, location, year, field")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ForEach(ConferenceSubcategory.allCases, id: \.rawValue) { category in
                            Toggle(model.text.subcategoryTitle(category), isOn: Binding(
                                get: { model.isSubcategorySelected(category) },
                                set: { _ in model.toggleSubcategory(category) }
                            ))
                            .disabled(model.selectedSubcategories == [category])
                        }
                    } label: {
                        Label(model.text.categories, systemImage: "square.grid.2x2")
                    }
                    .accessibilityIdentifier("conferences.categories")
                    .disabled(query.hasText)
                }
            }
        } detail: {
            if let first = matches.first(where: { $0.summary.display.remainingSeconds > 0 }) ?? matches.first {
                ConferenceDetailScreen(conference: first.conference, query: query)
            } else {
                ContentUnavailableView(model.text.noConferences, systemImage: "calendar.badge.exclamationmark")
            }
        }
    }

    @ViewBuilder private func rows(_ results: [Result], title: String, query: ConferenceQuery) -> some View {
        if !results.isEmpty {
            Section(title) {
                ForEach(results) { result in
                    NavigationLink {
                        ConferenceDetailScreen(conference: result.conference, query: query)
                    } label: {
                        DeadlineRowLabel(title: "\(result.conference.name) \(result.conference.year)",
                                         subtitle: result.summary.deadlineLabel, countdown: result.summary.display.text)
                    }
                }
            }
        }
    }
}

private struct ConferenceDetailScreen: View {
    @EnvironmentObject private var model: MobileAppModel
    let conference: Conference
    let query: ConferenceQuery
    @State private var presented: LiveDeadlineKey?

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(conference.fullName)
                        .font(.headline)
                    Text("\(conference.location) · \(String(conference.year))")
                        .foregroundStyle(.secondary)
                    Text(model.text.korean ? "출처 확인일 \(conference.sourceCheckedAt)" : "Source checked \(conference.sourceCheckedAt)")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if conference.deadlines.contains(where: { $0.type == .conferenceStart || $0.type == .conferenceEnd }) {
                    CalendarExport { add in
                        Button {
                            add(model.conferencePeriodCalendarEventDrafts(for: conference))
                        } label: {
                            Label(model.text.addConferencePeriod, systemImage: "calendar.badge.plus")
                        }
                    }
                }
            }

            Section(model.text.deadlines) {
                ForEach(model.summaries(for: conference, matching: query)) { summary in
                    VStack(alignment: .leading, spacing: 10) {
                        DeadlineRowLabel(title: summary.deadlineLabel,
                                         subtitle: summary.hasExactTime ? summary.sourceDateText : summary.localDateText,
                                         countdown: summary.display.text)

                        DeadlineSelectionButtons(source: summary.source)
                        if case .conference(let id, let deadlineID) = summary.source,
                           let deadline = conference.deadline(id: deadlineID),
                           let plan = LiveDeadlinePlan(deadline), plan.end > Date() {
                            Button {
                                presented = LiveDeadlineKey(id, deadlineID)
                            } label: {
                                Label(model.text.korean ? "실시간 현황" : "Live Activity", systemImage: "timer")
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            Section {
                if conference.websiteUrl.isWebURL {
                    Link(model.text.openConferenceWebsite, destination: conference.websiteUrl)
                }
                if conference.sourceUrl.isWebURL {
                    Link(model.text.openSourcePage, destination: conference.sourceUrl)
                }
            }
        }
        .safeAreaInset(edge: .bottom) { DeadlineChangeBanner() }
        .navigationTitle(conference.name)
        .sheet(item: $presented) { key in
            if let store = model.store {
                DeadlineDetailSheet(store: store, key: key, korean: model.text.korean)
            }
        }
    }
}

struct DeadlineSelectionButtons: View {
    @EnvironmentObject private var model: MobileAppModel
    let source: MobileDeadlineSource

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                model.select(source)
            } label: {
                Label(
                    model.isSelected(source) ? model.text.mainDeadline : model.text.setMainDday,
                    systemImage: model.isSelected(source) ? "checkmark.circle.fill" : "pin"
                )
            }
            .accessibilityAddTraits(model.isSelected(source) ? .isSelected : [])

            if !model.isSelected(source) {
                Button {
                    if model.isSecondarySelected(source) {
                        model.clearSecondarySelection()
                    } else {
                        model.selectSecondary(source)
                    }
                } label: {
                    Label(
                        model.isSecondarySelected(source) ? model.text.removeSecondaryDday : model.text.setSecondaryDday,
                        systemImage: model.isSecondarySelected(source) ? "minus.circle" : "plus.circle"
                    )
                }
            }
        }
        .buttonStyle(.bordered)
    }
}

#Preview {
    ConferenceBrowserScreen()
        .environmentObject(MobileAppModel())
}
