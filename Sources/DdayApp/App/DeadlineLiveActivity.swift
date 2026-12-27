import ActivityKit
import DdayCore
import SwiftUI
#if os(iOS)
import UIKit
import UserNotifications
#else
import AppKit
#endif

@MainActor
final class DdayShortcutRouter: ObservableObject {
    static let shared = DdayShortcutRouter()
    enum Destination { case calendar, deadline(LiveDeadlineKey) }
    @Published var destination: Destination?

    static func openCalendar() { shared.destination = .calendar }
    static func open(_ url: URL) {
        guard let key = LiveDeadlineKey(link: url) else { return }
        shared.destination = .deadline(key)
    }
}

/// ActivityKit owns persistence. Absence from the system list also represents user dismissal.
@MainActor
final class DeadlineActivityManager: ObservableObject {
    static let shared = DeadlineActivityManager()
    struct Current {
        let key: LiveDeadlineKey
        let name: String
        let end: Date
    }
    @Published private(set) var current: Current?
    @Published private(set) var busy = false
    @Published private(set) var enabled = false
    @Published var failure: String?
    #if os(iOS)
    @Published private(set) var lastStart: UUID?
    #endif
    private var catalog: ConferenceStore?
    private var korean = false
    private var needsRefresh = false
    private var expiryTask: Task<Void, Never>?

    static var supportsScheduling: Bool {
        if #available(iOS 26, macOS 27.3, *) { return true }
        return false
    }

    private var foreground: Bool {
        #if os(iOS)
        UIApplication.shared.applicationState == .active
        #else
        NSApp.isActive
        #endif
    }

    func refresh(_ store: ConferenceStore, korean: Bool) {
        catalog = store
        self.korean = korean
        reconcile()
    }

    func reconcile() {
        guard #available(macOS 27.3, *), let catalog, foreground else { return }
        guard !busy else { needsRefresh = true; return }
        busy = true
        Task {
            defer { finish() }
            enabled = ActivityAuthorizationInfo().areActivitiesEnabled
            var retained = false
            for activity in liveActivities {
                let key = activity.attributes.key
                guard !retained, let (conference, deadline) = key.resolve(in: catalog),
                      let plan = LiveDeadlinePlan(deadline), plan.end > Date() else {
                    await Self.endActivity(id: activity.id)
                    continue
                }
                if plan.end != activity.content.state.deadline {
                    // The scheduled alert and start time are immutable. Only replace a still-owned activity.
                    guard foreground else { return }
                    await Self.endActivity(id: activity.id)
                    do {
                        try request(conference, deadline, plan)
                    } catch { report(error) }
                }
                retained = true
            }
        }
    }

    func toggle(_ key: LiveDeadlineKey, replacing confirmed: LiveDeadlineKey?) {
        guard #available(macOS 27.3, *), !busy, foreground else { return }
        failure = nil
        busy = true
        Task {
            defer { finish() }
            let previous = liveActivities
            if previous.contains(where: { $0.attributes.key == key }) {
                for item in previous where item.attributes.key == key {
                    await Self.endActivity(id: item.id)
                }
                return
            }
            guard previous.allSatisfy({ $0.attributes.key == confirmed }),
                  let catalog, let (conference, deadline) = key.resolve(in: catalog),
                  let plan = LiveDeadlinePlan(deadline), plan.end > Date() else {
                failure = korean ? "일정이 바뀌었습니다. 다시 확인해 주세요." : "The deadline changed. Check it again."
                return
            }
            do {
                // A failed replacement must not discard the user's other conference.
                try request(conference, deadline, plan)
                #if os(iOS)
                lastStart = UUID()
                #endif
                for old in previous { await Self.endActivity(id: old.id) }
            } catch { report(error) }
        }
    }

    // Activity is not Sendable. Move only its identifier across the isolation boundary.
    @available(macOS 27.3, *)
    nonisolated private static func endActivity(id: String) async {
        let activity = Activity<DeadlineActivityAttributes>.activities.first { $0.id == id }
        await activity?.end(nil, dismissalPolicy: .immediate)
    }

    @available(macOS 27.3, *)
    private var liveActivities: [Activity<DeadlineActivityAttributes>] {
        Activity<DeadlineActivityAttributes>.activities.filter {
            $0.activityState != .dismissed && $0.activityState != .ended
        }
    }

    @available(macOS 27.3, *)
    private func request(_ conference: Conference, _ deadline: ConferenceDeadline, _ plan: LiveDeadlinePlan) throws {
        guard foreground, ActivityAuthorizationInfo().areActivitiesEnabled else { throw ActivityAuthorizationError.denied }
        #if os(macOS) && !APP_STORE
        let scheme = "dday-mac-live"
        #else
        let scheme = "dday-live"
        #endif
        let attributes = DeadlineActivityAttributes(
            key: LiveDeadlineKey(conference.id, deadline.id),
            title: "\(conference.name) \(conference.year)", label: ConferenceShortcutEntry(conference: conference, deadline: deadline).phase(korean: korean),
            korean: korean, scheme: scheme
        )
        let content = ActivityContent(state: DeadlineActivityAttributes.ContentState(deadline: plan.end), staleDate: plan.end)
        switch plan.phase(at: Date()) {
        case .scheduled:
            guard #available(iOS 26, *) else { throw ActivityAuthorizationError.unsupported }
            let alert = AlertConfiguration(
                title: "\(attributes.title) · \(attributes.label)",
                body: korean ? "마감까지 2시간 남았습니다." : "Two hours until the deadline.",
                sound: .default
            )
            _ = try Activity.request(attributes: attributes, content: content, pushType: nil,
                                     style: .standard, alertConfiguration: alert, start: plan.start)
        case .live:
            _ = try Activity.request(attributes: attributes, content: content, pushType: nil)
        case .ended: throw ActivityAuthorizationError.unsupported
        }
    }

    @available(macOS 27.3, *)
    private func finish() {
        current = liveActivities.first.map {
            Current(key: $0.attributes.key, name: "\($0.attributes.title) · \($0.attributes.label)",
                    end: $0.content.state.deadline)
        }
        expiryTask?.cancel()
        if let end = current?.end, end > Date() {
            expiryTask = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow))) }
                catch { return }
                self?.reconcile()
            }
        }
        busy = false
        if needsRefresh {
            needsRefresh = false
            reconcile()
        }
    }

    @available(macOS 27.3, *)
    private func report(_ error: Error) {
        enabled = ActivityAuthorizationInfo().areActivitiesEnabled
        switch error as? ActivityAuthorizationError {
        case .globalMaximumExceeded, .targetMaximumExceeded:
            failure = korean ? "실시간 현황 한도에 도달했습니다. 다른 현황을 종료한 뒤 다시 시도해 주세요."
                             : "Live Activity limit reached. End another activity and try again."
        case .denied:
            failure = korean ? "실시간 현황이 허용되어 있는지 확인하고 앱에서 다시 시도해 주세요."
                             : "Check Live Activity permissions and try again with Dday open."
        default:
            failure = (korean ? "실시간 현황을 시작하지 못했습니다. " : "Could not start Live Activity. ") + error.localizedDescription
        }
    }
}

/// Keep navigation separate from the user's filter and both pinned deadlines.
struct DeadlineCalendarScreen: View {
    let store: ConferenceStore
    let korean: Bool
    @Binding var presented: LiveDeadlineKey?
    @State private var focusedDate: Date?
    @ObservedObject private var manager = DeadlineActivityManager.shared

    var body: some View {
        VStack(spacing: 0) {
            if let current = manager.current {
                Button {
                    presented = current.key
                } label: {
                    Label(current.name, systemImage: "timer")
                        .lineLimit(1)
                }
                .buttonStyle(.borderless)
                .padding(8)
                .accessibilityIdentifier("deadline.current")
                Divider()
            }
            ConferenceCalendarView(conferences: store.conferences, korean: korean, focusedDate: focusedDate) { conference, deadline in
                presented = LiveDeadlineKey(conference.id, deadline.id)
            }
            .disabled(presented != nil)
        }
        .task(id: presented) { focus(presented) }
        .sheet(item: $presented) { key in
            DeadlineDetailSheet(store: store, key: key, korean: korean)
        }
    }

    private func focus(_ key: LiveDeadlineKey?) {
        if let (_, deadline) = key?.resolve(in: store),
           let date = try? DeadlineCalculator().calendarDate(for: deadline), focusedDate != date {
            focusedDate = date
        }
    }
}

struct DeadlineDetailSheet: View {
    let store: ConferenceStore
    let key: LiveDeadlineKey
    let korean: Bool
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var manager = DeadlineActivityManager.shared
    @State private var confirmation: DeadlineActivityManager.Current?
    @State private var overlappingReminder = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label(korean ? "일정 상세" : "Deadline details", systemImage: "calendar")
                    .font(.headline)
                Spacer()
                Button(korean ? "완료" : "Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("deadline.done")
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let (conference, deadline) = key.resolve(in: store) {
                        Text("\(conference.name) \(String(conference.year))")
                            .font(.title.bold())
                        Text(ConferenceShortcutEntry(conference: conference, deadline: deadline).phase(korean: korean))
                            .font(.title3.weight(.medium))
                        if let time = deadline.time, let date = try? DeadlineCalculator().date(for: deadline) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(localDate(date)).font(.headline)
                                Text("\(deadline.date) \(time) \(deadline.timezone)")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        } else if let label = deadline.timeStatus(korean: korean) {
                            Text("\(deadline.date) · \(deadline.timezone) · \(label)")
                        }
                        if let plan = LiveDeadlinePlan(deadline) {
                            if #available(macOS 27.3, *) {
                                Divider()
                                TimelineView(.periodic(from: Date(), by: 30)) { context in
                                    controls(plan, now: context.date)
                                }
                                .task(id: plan.start) {
                                    #if os(iOS)
                                    let pending = await UNUserNotificationCenter.current().pendingNotificationRequests()
                                    overlappingReminder = pending.contains { request in
                                        guard request.identifier.hasPrefix("dday-reminder-"),
                                              let trigger = request.trigger as? UNCalendarNotificationTrigger,
                                              let fire = trigger.nextTriggerDate() else { return false }
                                        return abs(fire.timeIntervalSince(plan.start)) < 60
                                    }
                                    #endif
                                }
                            }
                        }
                        Text(korean ? "출처 확인일 \(conference.sourceCheckedAt)" : "Source checked \(conference.sourceCheckedAt)")
                            .font(.footnote).foregroundStyle(.secondary)
                        if conference.sourceUrl.isWebURL {
                            Link(destination: conference.sourceUrl) {
                                Label(korean ? "공식 출처 열기" : "Open source", systemImage: "arrow.up.right.square")
                            }
                        }
                    } else {
                        Text(korean ? "목록에서 이 일정을 찾을 수 없습니다." : "This deadline is no longer listed.")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
            }
        }
        .padding(24)
        #if os(macOS)
        .frame(width: 460, height: 480)
        #else
        .presentationDetents([.medium, .large])
        .sensoryFeedback(.success, trigger: manager.lastStart)
        .sensoryFeedback(.error, trigger: manager.failure) { _, failure in failure != nil }
        #endif
        .onAppear { manager.refresh(store, korean: korean) }
        .confirmationDialog(korean ? "기존 실시간 현황을 교체할까요?" : "Replace Live Activity?",
                            isPresented: Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }),
                            titleVisibility: .visible, presenting: confirmation) { previous in
            Button(korean ? "교체" : "Replace", role: .destructive) {
                manager.toggle(key, replacing: previous.key)
            }
            Button(korean ? "취소" : "Cancel", role: .cancel) {}
        } message: { previous in
            Text(previous.name)
        }
    }

    private func localDate(_ date: Date) -> String {
        let style = Date.FormatStyle(date: .abbreviated, time: .shortened)
            .locale(Locale(identifier: korean ? "ko_KR" : "en_US"))
        return date.formatted(style) + " · " + (TimeZone.current.abbreviation(for: date) ?? TimeZone.current.identifier)
    }

    @ViewBuilder private func controls(_ plan: LiveDeadlinePlan, now: Date) -> some View {
        let phase = plan.phase(at: now)
        let scheduled = phase == .scheduled
        let selected = manager.current?.key == key
        VStack(alignment: .leading, spacing: 10) {
            Label(korean ? "실시간 현황" : "Live Activity", systemImage: "timer").font(.headline)
            if phase == .ended {
                Text(korean ? "마감되었습니다." : "This deadline has passed.")
            } else if !manager.enabled && !selected {
                Text(korean ? "실시간 현황을 사용할 수 없습니다. 시스템 설정에서 Dday의 권한을 확인해 주세요."
                            : "Live Activities are unavailable. Check Dday permissions in Settings.")
            } else if scheduled && !DeadlineActivityManager.supportsScheduling {
                Text((korean ? "시작 가능 시각 · " : "Start manually from ") + localDate(plan.start))
            } else {
                if scheduled {
                    Text((selected ? (korean ? "예약됨 · " : "Scheduled · ") : (korean ? "시작 · " : "Starts · ")) + localDate(plan.start))
                    Text(korean ? "시작할 때 알림이 울립니다." : "An alert sounds when the activity starts.")
                    if overlappingReminder {
                        Text(korean ? "같은 시각에 기존 Dday 알림도 있습니다." : "A Dday reminder is also scheduled for this time.")
                            .foregroundStyle(.orange)
                    }
                } else if selected {
                    Text(timerInterval: plan.start...plan.end, countsDown: true)
                        .font(.title2.monospacedDigit())
                }
                #if os(macOS)
                Text(korean ? "iPhone에서 시작한 현황이 Mac에도 보일 수 있습니다." : "An activity started on iPhone may also appear on this Mac.")
                    .font(.caption).foregroundStyle(.secondary)
                #endif
                let action = Button {
                    if !selected, let previous = manager.current {
                        confirmation = previous
                    } else {
                        manager.toggle(key, replacing: nil)
                    }
                } label: {
                    if selected {
                        Text(korean ? "실시간 현황 취소" : "Cancel Live Activity")
                    } else if scheduled {
                        Text(korean ? "마감 2시간 전부터 실시간 표시" : "Start 2 hours before the deadline")
                    } else {
                        Text(korean ? "지금 시작" : "Start now")
                    }
                }
                .disabled(manager.busy)
                .accessibilityIdentifier(selected ? "deadline.cancel" : "deadline.start")
                if #available(iOS 26, macOS 26, *) {
                    if selected { action.buttonStyle(.glass) }
                    else { action.buttonStyle(.glassProminent) }
                } else {
                    action.buttonStyle(.borderedProminent)
                }
            }
            if let failure = manager.failure {
                Text(failure).foregroundStyle(.red).font(.callout)
            }
        }
    }
}
