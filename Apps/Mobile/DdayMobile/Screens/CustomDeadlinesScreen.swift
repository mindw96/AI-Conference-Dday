import DdayCore
import SwiftUI

struct CustomDeadlinesScreen: View {
    @EnvironmentObject private var model: MobileAppModel
    @State private var editor: CustomDeadlineDraft?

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
                        if let original = summary.userDeadline {
                            CustomDeadlineRow(summary: summary, original: original) {
                                editor = CustomDeadlineDraft(editing: original)
                            }
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { DeadlineChangeBanner() }
            .navigationTitle(model.text.customTitle)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        editor = CustomDeadlineDraft()
                    } label: {
                        Label(model.text.addCustomDday, systemImage: "plus")
                    }
                    .accessibilityIdentifier("custom.add")
                }
            }
            .sheet(item: $editor) { draft in
                CustomDeadlineSheet(draft: draft)
                    .environmentObject(model)
            }
        }
    }
}

private struct CustomDeadlineRow: View {
    @EnvironmentObject private var model: MobileAppModel
    let summary: MobileDeadlineSummary
    let original: UserDeadline
    let edit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                DeadlineRowLabel(title: summary.title, subtitle: summary.deadlineLabel, countdown: summary.display.text)
                Button(action: edit) {
                    Image(systemName: "pencil").frame(width: 44, height: 44)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("\(model.text.editCustomDday) · \(summary.title)")
                .accessibilityIdentifier("custom.edit.\(original.id)")
            }

            Text(summary.localDateText)
                .font(.caption)
                .foregroundStyle(.secondary)

            if let note = original.note {
                Text(verbatim: note).font(.subheadline).lineLimit(3)
            }
            if let raw = original.url?.absoluteString, let url = UserDeadline.webURL(raw) {
                Link(destination: url) {
                    Label(url.host ?? raw, systemImage: "link")
                }
                .buttonStyle(.borderless)
            }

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

private struct CustomDeadlineSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: MobileAppModel
    @State var draft: CustomDeadlineDraft
    @State private var saveFailed = false

    var body: some View {
        var pickerCalendar = Calendar(identifier: .gregorian)
        pickerCalendar.timeZone = .gmt
        return NavigationStack {
            Form {
                Section {
                    TextField(model.text.name, text: $draft.name)
                        .accessibilityIdentifier("custom.name")
                    TextField(model.text.label, text: $draft.label)
                } footer: {
                    if !draft.editing {
                        Text(model.text.korean ? "저장하면 이 일정이 메인 D-Day로 설정됩니다." : "Saving sets this as your main D-Day.")
                    }
                }

                Section {
                    Group {
                        DatePicker(model.text.date, selection: $draft.wallTime, displayedComponents: .date)
                        Toggle(model.text.includeTime, isOn: $draft.hasTime)
                            .accessibilityIdentifier("custom.includeTime")
                        if draft.hasTime {
                            DatePicker(model.text.time, selection: $draft.wallTime, displayedComponents: .hourAndMinute)
                        }
                    }
                    .environment(\.timeZone, .gmt)
                    .environment(\.calendar, pickerCalendar)

                    NavigationLink {
                        CustomTimezoneList(selection: $draft.timezone)
                    } label: {
                        LabeledContent(model.text.timezone, value: draft.timezone)
                    }
                    .accessibilityIdentifier("custom.timezone")
                } footer: {
                    timePreview
                }

                Section {
                    TextField(model.text.customURL, text: $draft.url)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("custom.url")
                    if draft.invalidURL {
                        Text(model.text.invalidURL).font(.caption).foregroundStyle(.red)
                    }
                    TextField(model.text.customNote, text: $draft.note, axis: .vertical)
                        .lineLimit(2...6)
                        .accessibilityIdentifier("custom.note")
                }
            }
            .navigationTitle(draft.editing ? model.text.editCustomDday : model.text.addCustomDday)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(model.text.cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(model.text.save) {
                        if model.saveCustomDeadline(draft) { dismiss() }
                        else { saveFailed = true }
                    }
                    .disabled(!draft.canSave)
                    .accessibilityIdentifier("custom.save")
                }
            }
            .alert(model.text.korean ? "일정을 저장할 수 없습니다." : "Could not save deadline.", isPresented: $saveFailed) {
                Button(model.text.ok) {}
            }
        }
    }

    @ViewBuilder private var timePreview: some View {
        if let display = draft.display {
            if draft.hasTime {
                VStack(alignment: .leading, spacing: 4) {
                    preview(model.text.koreaTime, date: display.deadlineDate, zone: TimeZone(identifier: "Asia/Seoul")!)
                    preview(model.text.deviceTime, date: display.deadlineDate, zone: .current)
                }
            } else {
                Text(model.text.korean ? "시각 미정 · 선택한 날짜 그대로 표시합니다." : "Time unspecified. The selected date stays the same.")
            }
        } else {
            Text(model.text.invalidWallTime).foregroundStyle(.red)
        }
    }

    private func preview(_ title: String, date: Date, zone: TimeZone) -> some View {
        let format = Date.FormatStyle(
            date: .abbreviated, time: .shortened,
            locale: Locale(identifier: model.text.korean ? "ko_KR" : "en_US"),
            calendar: Calendar(identifier: .gregorian), timeZone: zone
        )
        return Text("\(title) · \(date.formatted(format))")
    }
}

private struct CustomTimezoneList: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: MobileAppModel
    @Binding var selection: String
    @State private var query = ""

    var body: some View {
        let device = TimeZone.current.identifier
        let common = ["AoE", "UTC", "Asia/Seoul", "Asia/Tokyo", "America/Los_Angeles", "America/New_York", "Europe/London"]
        let quick = [device] + common.filter { $0 != device }
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: " ", with: "_")
        let choices = quick + TimeZone.knownTimeZoneIdentifiers.filter { !quick.contains($0) }
        let aliases = ["AoE": "Anywhere on Earth", "Asia/Seoul": "서울", "Asia/Tokyo": "도쿄",
                       "America/Los_Angeles": "로스앤젤레스", "America/New_York": "뉴욕", "Europe/London": "런던"]
        let results = choices.filter {
            term.isEmpty || $0.localizedCaseInsensitiveContains(term) ||
                aliases[$0]?.localizedCaseInsensitiveContains(query) == true
        }
        List(results, id: \.self) { zone in
            Button {
                selection = zone
                dismiss()
            } label: {
                HStack {
                    VStack(alignment: .leading) {
                        Text(zone).foregroundStyle(.primary)
                        if zone == device {
                            Text(model.text.localTimezone).font(.caption).foregroundStyle(.secondary)
                        } else if let name = aliases[zone], model.text.korean || zone == "AoE" {
                            Text(name).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if zone == selection { Image(systemName: "checkmark").accessibilityHidden(true) }
                }
                .contentShape(Rectangle())
            }
            .accessibilityAddTraits(zone == selection ? .isSelected : [])
        }
        .searchable(text: $query, prompt: model.text.searchTimezones)
        .navigationTitle(model.text.timezone)
        .overlay {
            if results.isEmpty { ContentUnavailableView.search(text: query) }
        }
    }
}

#Preview {
    CustomDeadlinesScreen()
        .environmentObject(MobileAppModel())
}
