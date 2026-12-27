#if os(iOS) || os(macOS)
import SwiftUI
#if os(iOS)
import UIKit
#endif

public struct DeadlineFilterMenu: View {
    @Binding var selection: DeadlineFilter
    let korean: Bool

    public init(selection: Binding<DeadlineFilter>, korean: Bool) {
        _selection = selection
        self.korean = korean
    }

    public var body: some View {
        let title = korean ? "일정 유형" : "Event type"
        Menu {
            Picker(title, selection: $selection) {
                ForEach(DeadlineFilter.allCases, id: \.self) { filter in
                    Text(filter.title(korean: korean)).tag(filter)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Label(selection.title(korean: korean), systemImage: selection == .all ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                .frame(minHeight: 32)
        }
        .accessibilityLabel(title)
        .accessibilityValue(selection.title(korean: korean))
        .accessibilityIdentifier("deadline.filter")
    }
}

struct ConferenceCalendarFilterSheet: View {
    let conferences: [Conference]
    let korean: Bool
    @Binding var filter: ConferenceCalendarFilter

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    private var results: [String] {
        let search = ConferenceQuery(query)
        return Set(conferences.filter { !search.deadlines(in: $0).isEmpty }.map(\.name))
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(korean ? "학회 필터" : "Conference filter")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(korean ? "완료" : "Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("calendar.filter.done")
            }
            .padding([.horizontal, .top])
            TextField(korean ? "학회명, 개최지, 연도, 분야" : "Conference, location, year, field", text: $query)
                .textFieldStyle(.roundedBorder)
                .focused($searchFocused)
                .onAppear {
                    #if os(iOS)
                    searchFocused = UIDevice.current.userInterfaceIdiom == .pad
                    #else
                    searchFocused = true
                    #endif
                }
                .padding(.horizontal)
                .accessibilityIdentifier("calendar.filter.search")
            List {
                choice(korean ? "전체 학회" : "All conferences", selected: filter == .all) { filter = .all }
                    .accessibilityIdentifier("calendar.filter.all")
                if results.isEmpty {
                    Text(korean ? "검색 결과가 없습니다." : "No conferences found.")
                        .foregroundStyle(.secondary)
                }
                ForEach(results, id: \.self) { name in
                    choice(name, selected: isSelected(name)) { filter = filter.toggling(name) }
                        .accessibilityIdentifier("calendar.filter.series." + name)
                }
            }
            .listStyle(.plain)
        }
#if os(macOS)
        .frame(minWidth: 320, idealWidth: 380, minHeight: 320, idealHeight: 440)
#endif
    }

    private func isSelected(_ name: String) -> Bool {
        guard case .selected(let names) = filter else { return false }
        return names.contains(name)
    }

    private func choice(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(verbatim: title)
                    .multilineTextAlignment(.leading)
                Spacer()
                if selected {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
#endif
