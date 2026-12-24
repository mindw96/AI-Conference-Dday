import DdayCore
import SwiftUI

struct CustomDeadlinesScreen: View {
    @EnvironmentObject private var model: MobileAppModel
    @State private var isShowingAddSheet = false

    var body: some View {
        NavigationStack {
            List {
                if model.customDeadlineSummaries.isEmpty {
                    ContentUnavailableView(
                        model.text.noCustomDeadlines,
                        systemImage: "calendar.badge.plus"
                    )
                } else {
                    ForEach(model.customDeadlineSummaries) { summary in
                        CustomDeadlineRow(summary: summary)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { DeadlineChangeBanner() }
            .navigationTitle(model.text.customTitle)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        isShowingAddSheet = true
                    } label: {
                        Label(model.text.addCustomDday, systemImage: "plus")
                    }
                }
            }
            .sheet(isPresented: $isShowingAddSheet) {
                AddCustomDeadlineSheet()
                    .environmentObject(model)
            }
        }
    }
}

private struct CustomDeadlineRow: View {
    @EnvironmentObject private var model: MobileAppModel
    let summary: MobileDeadlineSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DeadlineRowLabel(title: summary.title, subtitle: summary.deadlineLabel, countdown: summary.display.text)

            Text(summary.localDateText)
                .font(.caption)
                .foregroundStyle(.secondary)

            DeadlineSelectionButtons(source: summary.source)
        }
        .padding(.vertical, 6)
        .swipeActions(allowsFullSwipe: false) {
            Button(role: .destructive) {
                model.removeCustomDeadline(source: summary.source)
            } label: {
                Label(model.text.delete, systemImage: "trash")
            }
        }
    }
}

private struct AddCustomDeadlineSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: MobileAppModel

    @State private var name = ""
    @State private var label = "Deadline"
    @State private var date = MobileAppModel.defaultCustomDeadlineDate()
    @State private var timezone: CustomDeadlineTimezone = .aoe

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(model.text.name, text: $name)
                    TextField(model.text.label, text: $label)
                    DatePicker(model.text.date, selection: $date)
                    Picker(model.text.timezone, selection: $timezone) {
                        Text("AoE").tag(CustomDeadlineTimezone.aoe)
                        Text(model.text.localTimezone).tag(CustomDeadlineTimezone.local)
                    }
                } footer: {
                    Text(model.text.korean ? "저장하면 이 일정이 메인 D-Day로 설정됩니다." : "Saving sets this as your main D-Day.")
                }
            }
            .navigationTitle(model.text.addCustomDday)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(model.text.cancel) {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button(model.text.save) {
                        model.addCustomDeadline(
                            name: name,
                            label: label,
                            date: date,
                            timezone: timezone
                        )
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

#Preview {
    CustomDeadlinesScreen()
        .environmentObject(MobileAppModel())
}
