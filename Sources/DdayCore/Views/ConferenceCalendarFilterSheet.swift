#if os(iOS) || os(macOS)
import SwiftUI
#if os(iOS)
import UIKit
#endif

struct ConferenceCalendarFilterSheet: View {
    let conferences: [Conference]
    let korean: Bool
    @Binding var filter: ConferenceCalendarFilter

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    private var results: [String] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = conferences.filter {
            term.isEmpty || $0.name.localizedCaseInsensitiveContains(term) || $0.fullName.localizedCaseInsensitiveContains(term)
        }
        return Set(matches.map(\.name)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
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
            TextField(korean ? "학회 검색" : "Search conferences", text: $query)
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
