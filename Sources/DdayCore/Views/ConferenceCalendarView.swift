#if os(iOS) || os(macOS)
import SwiftUI

public struct ConferenceCalendarView: View {
    public let conferences: [Conference]
    public let korean: Bool
    private let focusedDate: Date?
    private let onOpenDeadline: ((Conference, ConferenceDeadline) -> Void)?

    @Environment(\.calendar) private var systemCalendar
    @Environment(\.timeZone) private var timeZone
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    @FocusState private var gridFocused: Bool
    #if os(iOS)
    @State private var page: Int? = 0
    #endif
    @AppStorage("calendarConferenceFilter") private var filter: ConferenceCalendarFilter = .all
    @AppStorage("calendarDeadlineFilter") private var phase: DeadlineFilter = .all
    @State private var showingFilter = false
    @State private var selected: Date
    @State private var index: ConferenceCalendarIndex?

    public init(
        conferences: [Conference],
        korean: Bool,
        focusedDate: Date? = nil,
        onOpenDeadline: ((Conference, ConferenceDeadline) -> Void)? = nil
    ) {
        self.conferences = conferences
        self.korean = korean
        self.focusedDate = focusedDate
        self.onOpenDeadline = onOpenDeadline
        _selected = State(initialValue: focusedDate ?? .now)
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: korean ? "ko_KR" : "en_US")
        calendar.timeZone = timeZone
        calendar.firstWeekday = systemCalendar.firstWeekday
        return calendar
    }

    private var dateStyle: Date.FormatStyle {
        Date.FormatStyle(locale: calendar.locale ?? .current, calendar: calendar, timeZone: timeZone)
    }

    public var body: some View {
        let agenda = ConferenceCalendarAgenda(
            selected: selected, events: events(on: selected),
            noSeries: selectedSeries?.isEmpty == true,
            filtered: filter != .all || phase != .all, korean: korean, dateStyle: dateStyle,
            showAll: { filter = .all; phase = .all }, onOpenDeadline: onOpenDeadline
        )
        GeometryReader { geometry in
            // Allow at least 456 pt for the seven columns and 344 pt for the agenda.
            if geometry.size.width >= 800 && !typeSize.isAccessibilitySize {
                let width = min(geometry.size.width, 1240)
                HStack(spacing: 0) {
                    monthPane.frame(width: width * 0.57)
                    Divider()
                    agenda.pane
                }
                .frame(width: width)
                .frame(maxWidth: .infinity)
            } else {
                #if os(iOS)
                NavigationStack {
                    compactCalendar(agenda)
                        .navigationTitle(korean ? "학회 달력" : "Conference Calendar")
                        .navigationBarTitleDisplayMode(.inline)
                }
                #else
                compactCalendar(agenda)
                #endif
            }
        }
        .disabled(showingFilter)
        .sheet(isPresented: $showingFilter, onDismiss: { gridFocused = true }) {
            ConferenceCalendarFilterSheet(conferences: conferences, korean: korean, filter: $filter,
                                          phase: phase, selectDate: select)
        }
        .onAppear(perform: rebuildIndex)
        .onCalendarChange(of: isEnabled) {
            if isEnabled && !showingFilter { gridFocused = true }
        }
        .onCalendarChange(of: conferences, perform: rebuildIndex)
        .onCalendarChange(of: timeZone, perform: rebuildIndex)
        .onCalendarChange(of: focusedDate) {
            if let focusedDate { selected = focusedDate }
        }
    }

    private func compactCalendar(_ agenda: ConferenceCalendarAgenda) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                controls(showHeader: true)
                monthGrid
                Divider()
                agenda
            }
            .frame(maxWidth: 740)
            .padding()
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private var monthPane: some View {
#if os(iOS)
        if #available(iOS 27.3, *) {
            NavigationStack {
                monthScrollView(showHeader: false)
                    .navigationTitle(selected.formatted(dateStyle.year().month(.wide)))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) { navigationButtons }
                    }
            }
            .toolbarContainerBehavior(.local)
        } else {
            monthScrollView(showHeader: true)
        }
#else
        monthScrollView(showHeader: true)
#endif
    }

    private func monthScrollView(showHeader: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                controls(showHeader: showHeader)
                monthGrid
            }
            .padding()
        }
    }

    @ViewBuilder private func controls(showHeader: Bool) -> some View {
        // In the wide iPad layout the system toolbar already supplies its own material.
        let actions = VStack(alignment: .leading, spacing: 12) {
            if showHeader { monthControls }
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading))
                                                       : AnyLayout(HStackLayout(spacing: 8))
            layout {
                filterButton
                DeadlineFilterMenu(selection: $phase, korean: korean)
            }
        }
        if #available(iOS 26, macOS 26, *) {
            GlassEffectContainer(spacing: 6) {
                actions.buttonStyle(.glass)
            }
        } else {
            actions.buttonStyle(.bordered)
        }
    }

    private var filterButton: some View {
        Button {
            showingFilter = true
        } label: {
            Label(filterSummary, systemImage: "calendar")
                .calendarTouchTarget()
        }
        .keyboardShortcut("f", modifiers: .command)
        .accessibilityLabel(korean ? "학회 필터" : "Conference filter")
        .accessibilityValue(filterSummary)
        .accessibilityIdentifier("calendar.filter")
    }

    private var selectedSeries: [String]? {
        guard case .selected(let names) = filter else { return nil }
        return names.intersection(conferences.map(\.name)).sorted()
    }

    private var filterSummary: String {
        guard let names = selectedSeries else { return korean ? "전체 학회" : "All conferences" }
        if names.count == 1 { return names[0] }
        return korean ? "선택한 학회 \(names.count)개" : "\(names.count) conferences selected"
    }

    private func rebuildIndex() {
        index = ConferenceCalendarIndex(conferences: conferences, calendar: calendar)
    }

    // A filter change only affects the visible events, not the time zone conversion.
    private func events(on date: Date) -> [ConferenceCalendarEvent] {
        let events = index?.events(on: date).filter { phase.includes($0.deadline) } ?? []
        guard case .selected(let names) = filter else { return events }
        return events.filter { names.contains($0.conference.name) }
    }

    private var monthTitle: some View {
        Text(selected.formatted(dateStyle.year().month(.wide)))
            .font(.title2.weight(.semibold))
            .accessibilityAddTraits(.isHeader)
    }

    private var monthControls: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                monthTitle.fixedSize()
                Spacer()
                navigationButtons
            }
            VStack(alignment: .leading) {
                monthTitle
                navigationButtons
            }
        }
    }

    private var navigationButtons: some View {
        HStack(spacing: 6) {
            monthButton(-1, symbol: "chevron.backward", title: korean ? "이전 달" : "Previous month")
            Button {
                select(.now)
            } label: {
                Text(korean ? "오늘" : "Today").calendarTouchTarget()
            }
            .fixedSize()
            .keyboardShortcut("t", modifiers: .command)
            .accessibilityIdentifier("calendar.today")
            monthButton(1, symbol: "chevron.forward", title: korean ? "다음 달" : "Next month")
        }
    }

    private func monthButton(_ offset: Int, symbol: String, title: String) -> some View {
        Button {
            moveMonth(offset)
        } label: {
            Image(systemName: symbol)
                .calendarTouchTarget()
        }
        .keyboardShortcut(offset < 0 ? .leftArrow : .rightArrow, modifiers: .command)
        .accessibilityLabel(title)
        .accessibilityIdentifier(offset < 0 ? "calendar.previousMonth" : "calendar.nextMonth")
        .help(title)
    }

    private func select(_ date: Date) {
        selected = date
        gridFocused = true
    }

    private func moveMonth(_ offset: Int) {
        guard let start = calendar.dateInterval(of: .month, for: selected)?.start,
              let next = calendar.date(byAdding: .month, value: offset, to: start) else { return }
        select(next)
    }

    private func moveDay(_ offset: Int) {
        if let day = calendar.date(byAdding: .day, value: offset, to: selected) {
            select(day)
        }
    }

    @ViewBuilder private var monthGrid: some View {
        if #available(iOS 17, macOS 14, *) {
            monthPages
                .focusable()
                .focusEffectDisabled()
                .focused($gridFocused)
                .onAppear { gridFocused = isEnabled && !showingFilter }
                .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
                    guard isEnabled, !showingFilter,
                          press.modifiers.isDisjoint(with: [.command, .control, .option, .shift]) else { return .ignored }
                    switch press.key {
                    case .leftArrow: moveDay(-1)
                    case .rightArrow: moveDay(1)
                    case .upArrow: moveDay(-7)
                    case .downArrow: moveDay(7)
                    default: return .ignored
                    }
                    return .handled
                }
        } else {
            #if os(macOS)
            monthPages
                .focusable()
                .focused($gridFocused)
                .onAppear { gridFocused = isEnabled && !showingFilter }
                .onMoveCommand { direction in
                    guard isEnabled, !showingFilter else { return }
                    switch direction {
                    case .left: moveDay(-1)
                    case .right: moveDay(1)
                    case .up: moveDay(-7)
                    case .down: moveDay(7)
                    @unknown default: break
                    }
                }
            #endif
        }
    }

    @ViewBuilder private var monthPages: some View {
        let start = calendar.dateInterval(of: .month, for: selected)?.start ?? selected
        #if os(iOS)
        // Let the two native scroll views resolve horizontal and vertical gestures.
        let pages = ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 0) {
                ForEach(-1...1, id: \.self) { offset in
                    if let month = calendar.date(byAdding: .month, value: offset, to: start) {
                        grid(for: month)
                            .containerRelativeFrame(.horizontal)
                            .accessibilityHidden(offset != 0)
                            .id(offset)
                    }
                }
            }
            .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.paging)
        .defaultScrollAnchor(.center)
        .scrollPosition(id: $page, anchor: .center)
        if #available(iOS 18, *) {
            pages.onScrollPhaseChange { _, phase in
                if phase == .idle { finishPaging() }
            }
        } else {
            pages.onChange(of: page) { finishPaging() }
        }
        #else
        grid(for: start)
            .id(start)
            .transition(.opacity)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: start)
        #endif
    }

    #if os(iOS)
    private func finishPaging() {
        guard let offset = page, offset != 0 else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            moveMonth(offset)
            page = 0
        }
    }
    #endif

    private func grid(for month: Date) -> some View {
        let calendar = self.calendar
        let columns = Array(repeating: GridItem(.flexible(minimum: 0), spacing: 2), count: 7)
        return LazyVGrid(columns: columns, spacing: 3) {
            ForEach(0..<7) { offset in
                let weekday = (calendar.firstWeekday - 1 + offset) % 7
                Text(calendar.shortStandaloneWeekdaySymbols[weekday])
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .accessibilityLabel(calendar.standaloneWeekdaySymbols[weekday])
            }
            if let start = calendar.dateInterval(of: .month, for: month)?.start,
               let days = calendar.range(of: .day, in: .month, for: start) {
                let padding = (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
                // Keep leading blanks distinct from the positive day numbers in this grid.
                ForEach(-padding..<0, id: \.self) { _ in
                    Color.clear.frame(height: 1).accessibilityHidden(true)
                }
                ForEach(days, id: \.self) { number in
                    if let date = calendar.date(byAdding: .day, value: number - 1, to: start) {
                        dayCell(number, date: date, events: events(on: date))
                    }
                }
            }
        }
    }

    private func dayCell(_ number: Int, date: Date, events: [ConferenceCalendarEvent]) -> some View {
        let isSelected = calendar.isDate(date, inSameDayAs: selected)
        let isToday = calendar.isDateInToday(date)
        let countLabel = korean ? "일정 \(events.count)개" : "\(events.count) \(events.count == 1 ? "event" : "events")"
        let id = calendar.dateComponents([.year, .month, .day], from: date)
        return Button {
            select(date)
        } label: {
            VStack(spacing: 2) {
                Text(verbatim: String(number))
                    .font(.callout.weight(isToday || isSelected ? .bold : .regular))
                    .foregroundStyle(isToday ? Color.accentColor : .primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                if let first = events.first {
                    if typeSize.isAccessibilitySize {
                        Circle().fill(Color.accentColor).frame(width: 6, height: 6)
                    } else {
                        Text(verbatim: first.conference.name)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        if events.count > 1 {
                            Text(verbatim: "+\(events.count - 1)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding(.top, 4)
            .padding(.horizontal, 1)
            .frame(maxWidth: .infinity, minHeight: 58, alignment: .top)
            .background(isSelected ? Color.accentColor.opacity(0.14) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isSelected)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(String(format: "calendar.day.%04d-%02d-%02d", id.year ?? 0, id.month ?? 0, number))
        .accessibilityLabel(date.formatted(dateStyle.weekday(.wide).month(.wide).day().year()))
        .accessibilityValue([isToday ? (korean ? "오늘" : "Today") : "", countLabel,
                             events.first?.conference.name ?? ""].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private extension View {
    func calendarTouchTarget() -> some View {
        #if os(iOS)
        frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        #else
        self
        #endif
    }

    @ViewBuilder func onCalendarChange<Value: Equatable>(of value: Value, perform action: @escaping () -> Void) -> some View {
        if #available(iOS 17, macOS 14, *) {
            onChange(of: value) { action() }
        } else {
            onChange(of: value) { _ in action() }
        }
    }
}
#endif
