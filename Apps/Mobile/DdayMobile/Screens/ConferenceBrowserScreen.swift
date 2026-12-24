import DdayCore
import SwiftUI

struct ConferenceBrowserScreen: View {
    @EnvironmentObject private var model: MobileAppModel

    var body: some View {
        NavigationSplitView {
            List {
                ForEach(ConferenceSubcategory.allCases, id: \.rawValue) { subcategory in
                    Button {
                        model.toggleSubcategory(subcategory)
                    } label: {
                        HStack {
                            Text(model.text.subcategoryTitle(subcategory))
                            Spacer()
                            if model.isSubcategorySelected(subcategory) {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.tint)
                            }
                        }
                    }
                }
            }
            .navigationTitle(model.text.categories)
        } content: {
            List {
                ForEach(model.selectedSubcategories, id: \.rawValue) { subcategory in
                    let conferences = model.conferences(in: subcategory)
                    if !conferences.isEmpty {
                        Section(model.text.subcategoryTitle(subcategory)) {
                            ForEach(conferences) { conference in
                                NavigationLink {
                                    ConferenceDetailScreen(conference: conference)
                                } label: {
                                    ConferenceRow(conference: conference)
                                }
                            }
                        }
                    }

                    let pastConferences = model.pastConferences(in: subcategory)
                    if !pastConferences.isEmpty {
                        Section("\(model.text.subcategoryTitle(subcategory)) - \(model.text.pastConferences)") {
                            ForEach(pastConferences) { conference in
                                NavigationLink {
                                    ConferenceDetailScreen(conference: conference)
                                } label: {
                                    ConferenceRow(conference: conference)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle(
                model.selectedSubcategories.count == 1
                    ? model.text.subcategoryTitle(model.firstSelectedSubcategory)
                    : model.text.selectedCategories
            )
        } detail: {
            if let conference = model.selectedCategoryConferences().first {
                ConferenceDetailScreen(conference: conference)
            } else {
                ContentUnavailableView(
                    model.text.noConferences,
                    systemImage: "calendar.badge.exclamationmark"
                )
            }
        }
    }
}

private struct ConferenceRow: View {
    @EnvironmentObject private var model: MobileAppModel
    let conference: Conference

    var body: some View {
        let summary = model.summary(for: conference)

        DeadlineRowLabel(title: conference.name, subtitle: summary?.deadlineLabel, countdown: summary?.display.text)
    }
}

private struct ConferenceDetailScreen: View {
    @EnvironmentObject private var model: MobileAppModel
    let conference: Conference
    @State private var presented: LiveDeadlineKey?

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(conference.fullName)
                        .font(.headline)
                    Text("\(conference.location) - \(conference.year)")
                        .foregroundStyle(.secondary)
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
                ForEach(model.summaries(for: conference)) { summary in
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
