import SwiftUI

struct WatchDeadlineView: View {
    let state: WatchDeadlineState?
    let receivedAt: Date?

    private var usesKorean: Bool {
        state?.usesKorean ?? (Locale.current.language.languageCode?.identifier == "ko")
    }

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                ScrollView {
                    VStack(spacing: 12) {
                        if let main = state?.snapshot, let second = state?.secondarySnapshot {
                            VStack(spacing: 5) {
                                deadlineCard(main, selection: .main, compact: true, now: context.date)
                                Divider()
                                deadlineCard(second, selection: .secondary, compact: true, now: context.date)
                            }
                        } else if let second = state?.secondarySnapshot {
                            deadlineCard(second, selection: .secondary, now: context.date)
                        } else {
                            deadlineCard(state?.snapshot, selection: .main, now: context.date)
                        }

                        Text(usesKorean
                             ? "iPhone의 Dday에서 메인 일정과 두 번째 일정을 선택하거나 변경하세요."
                             : "Choose or change your main and second deadlines in Dday on iPhone.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)

                        if let receivedAt {
                            VStack(spacing: 2) {
                                Text(usesKorean ? "마지막 동기화" : "Last synced")
                                Text(receivedAt, format: .dateTime.month().day().hour().minute())
                            }
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        } else {
                            Text(usesKorean ? "iPhone 연결을 기다리고 있습니다." : "Waiting to connect to iPhone.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 8)
                }
            }
            .navigationTitle("Dday")
        }
    }

    private func deadlineCard(
        _ snapshot: MobileWidgetDeadlineSnapshot?, selection: DeadlineWidgetSelection,
        compact: Bool = false, now: Date
    ) -> some View {
        let role = selection == .main
            ? (usesKorean ? "메인 일정" : "Main deadline")
            : (usesKorean ? "두 번째 일정" : "Second deadline")
        let day = WatchDeadlineState.dayText(for: snapshot, now: now)
        let title = snapshot?.title ?? "Dday"
        let phase = state?.distinguishingPhase(for: selection)
        return VStack(spacing: compact ? 1 : 4) {
            if !compact && selection == .secondary {
                Text(role)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(phase.map { "\(title) · \($0)" } ?? title)
                .font(.headline)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Text(day)
                .font(.system(compact ? .title2 : .largeTitle, design: .rounded, weight: .bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(compact ? 0.65 : 0.5)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(state?.accessibilityText(for: selection, day: day)
                            ?? (usesKorean ? "선택된 일정 없음" : "No selected deadline"))
        .privacySensitive()
    }
}

#Preview("Waiting for iPhone") {
    WatchDeadlineView(state: nil, receivedAt: nil)
}
